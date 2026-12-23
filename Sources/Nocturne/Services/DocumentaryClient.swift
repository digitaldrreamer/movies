import Foundation
import NocturneCore

struct DocumentaryPublisher: Identifiable {
    var id: String
    var name: String
    var focus: String
    var url: String
    static let curated: [DocumentaryPublisher] = [
        .init(id: "UCW39zufHfsuGgpLviKh297Q", name: "DW Documentary", focus: "Society, science & the wider world", url: "https://www.youtube.com/@DWDocumentary"),
        .init(id: "UC3ScyryU9Oy9Wse3a8OAmYQ", name: "PBS FRONTLINE", focus: "Investigative reporting & current affairs", url: "https://www.youtube.com/@frontline"),
        .init(id: "UCVogAsASqbceBmQMi1WA39g", name: "ARTE.tv Documentary", focus: "Culture, history & European perspectives", url: "https://www.youtube.com/@artetvdocumentary"),
        .init(id: "UCeihXBww7ckKsKDF3JX13gA", name: "NFB", focus: "Independent Canadian documentary filmmaking", url: "https://www.nfb.ca/documentary/")
    ]
}

extension Result where Failure == Error {
    static func capture(_ operation: () async throws -> Success) async -> Self {
        do { return .success(try await operation()) } catch { return .failure(error) }
    }
}

struct DocumentaryClient {
    func latest() async throws -> [MediaItem] {
        try await withThrowingTaskGroup(of: [MediaItem].self) { group in
            for publisher in DocumentaryPublisher.curated {
                group.addTask {
                    var request = URLRequest(url: URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(publisher.id)")!)
                    request.timeoutInterval = 15
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return [] }
                    let delegate = FeedParser(publisher: publisher.name)
                    let parser = XMLParser(data: data); parser.delegate = delegate
                    parser.shouldResolveExternalEntities = false
                    guard parser.parse() else { return [] }
                    return delegate.items
                }
            }
            var all: [MediaItem] = []
            // Successful publishers survive a timeout or failure from another feed.
            while !group.isEmpty {
                do { if let items = try await group.next() { all += items } } catch { continue }
            }
            if all.isEmpty { throw ProviderError.invalidResponse }
            return CatalogMerge.deduplicate(all)
        }
    }
}

private final class FeedParser: NSObject, XMLParserDelegate {
    let publisher: String
    var items: [MediaItem] = []
    private var inEntry = false
    private var element = ""
    private var value = ""
    private var videoID = "", title = "", descriptionText = "", published = ""
    init(publisher: String) { self.publisher = publisher }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        element = name; value = ""
        if name == "entry" { inEntry = true; videoID = ""; title = ""; descriptionText = ""; published = "" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { value += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard inEntry else { return }
        switch name {
        case "yt:videoId": videoID = value.trimmingCharacters(in: .whitespacesAndNewlines)
        case "title": title = value
        case "media:description": descriptionText = String(value.prefix(1400))
        case "published": published = String(value.prefix(4))
        case "entry":
            inEntry = false
            let text = title.lowercased()
            guard !videoID.isEmpty, !title.isEmpty,
                  !["trailer", "teaser", "#shorts", "preview", "podcast", "extended interview"].contains(where: text.contains) else { return }
            items.append(MediaItem(id: "youtube:\(videoID)", title: title, year: published, synopsis: descriptionText,
                genres: ["Documentary"], posterURL: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg",
                backdropURL: "https://i.ytimg.com/vi/\(videoID)/maxresdefault.jpg", youtubeID: videoID, publisher: publisher))
        default: break
        }
        value = ""
    }
}
