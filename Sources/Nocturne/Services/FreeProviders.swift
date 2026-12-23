import Foundation
import NocturneCore

struct AddonProvider: Identifiable, Codable, Sendable {
    var id: String { root }
    var name: String
    var root: String
    var kind: String? = nil
    static let defaults = [
        AddonProvider(name: "Torrentio", root: "https://torrentio.strem.fun"),
        AddonProvider(name: "TorrentsDB", root: "https://torrentsdb.com"),
        AddonProvider(name: "Peerflix", root: "https://addon.peerflix.mov"),
        AddonProvider(name: "YTS", root: "https://movies-api.accel.li/api/v2", kind: "yts"),
        AddonProvider(name: "EZTV", root: "https://eztvx.to/api", kind: "eztv")
    ]
}

struct FreeSourceClient: Sendable {
    var providers: [AddonProvider]
    func sources(item: MediaItem, season: Int?, episode: Int?, onUpdate: (@Sendable (SourceBatch) async -> Void)? = nil) async -> SourceBatch {
        guard let imdb = item.imdbID else { return SourceBatch() }
        let identifier = item.kind == .series ? "\(imdb):\(season ?? 1):\(episode ?? 1)" : imdb
        let kind = item.kind.rawValue
        return await SourceMerge.collect(providers: providers.map(\.name), onUpdate: onUpdate) { name in
            guard let provider = providers.first(where: { $0.name == name }),
                  let base = URL(string: provider.root) else { throw ProviderError.invalidResponse }
            if provider.kind == "yts" { return try await LegacyTorrentClient.yts(base: base, item: item) }
            if provider.kind == "eztv" { return try await LegacyTorrentClient.eztv(base: base, item: item, season: season ?? 1, episode: episode ?? 1) }
            let url = base.appendingPathComponent("stream").appendingPathComponent(kind).appendingPathComponent(identifier + ".json")
            var request = URLRequest(url: url); request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else { throw ProviderError.response(http.statusCode) }
            guard data.count < 8_000_000 else { throw ProviderError.invalidResponse }
            return try JSONDecoder().decode(Page.self, from: data).streams.compactMap { $0.freeSource(provider: name) }
        }
    }
    private struct Page: Decodable { var streams: [AddonStream] }
}

enum LegacyTorrentClient {
    private static func object(_ base: URL, path: String, query: [URLQueryItem]) async throws -> [String: Any] {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!); request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ProviderError.response(http.statusCode) }
        guard data.count < 5_000_000, let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ProviderError.invalidResponse }
        return result
    }
    static func yts(base: URL, item: MediaItem) async throws -> [SourceOption] {
        guard item.kind == .movie, let imdb = item.imdbID else { return [] }
        let page = try await object(base, path: "list_movies.json", query: [.init(name: "query_term", value: imdb), .init(name: "limit", value: "20")])
        guard let data = page["data"] as? [String: Any] else { throw ProviderError.invalidResponse }
        let movies = data["movies"] as? [[String: Any]] ?? []
        return movies.filter { $0["imdb_code"] as? String == imdb }.flatMap { movie -> [SourceOption] in
            (movie["torrents"] as? [[String: Any]] ?? []).compactMap { torrent in
                guard let hash = torrent["hash"] as? String else { return nil }
                let quality = torrent["quality"] as? String ?? "Unknown quality"
                let codec = torrent["video_codec"] as? String ?? ""
                let peers = torrent["seeds"] as? Int ?? 0
                return SourceOption(hash: hash, title: "YTS · \(quality)", detail: "\(codec) · 👤 \(peers) reported seeders",
                                    provider: "YTS", size: torrent["size_bytes"] as? Int64)
            }
        }
    }
    static func eztv(base: URL, item: MediaItem, season: Int, episode: Int) async throws -> [SourceOption] {
        guard item.kind == .series, let imdb = item.imdbID else { return [] }
        // Fetch enough matching rows for a season, while bounding the response size.
        let page = try await object(base, path: "get-torrents", query: [.init(name: "imdb_id", value: imdb.replacingOccurrences(of: "tt", with: "")), .init(name: "limit", value: "100")])
        let torrents = page["torrents"] as? [[String: Any]] ?? []
        func number(_ value: Any?) -> Int? { (value as? Int) ?? (value as? String).flatMap(Int.init) }
        return torrents.filter { number($0["season"]) == season && number($0["episode"]) == episode }.compactMap {
            guard let hash = $0["hash"] as? String else { return nil }
            let title = $0["title"] as? String ?? "EZTV"
            let size = ($0["size_bytes"] as? Int64) ?? ($0["size_bytes"] as? String).flatMap(Int64.init)
            return SourceOption(hash: hash, title: title, detail: "👤 \(number($0["seeds"]) ?? 0) reported seeders", provider: "EZTV",
                                filename: $0["filename"] as? String, size: size)
        }
    }
}

struct CinemetaClient {
    private let root = URL(string: "https://v3-cinemeta.strem.io")!
    private func request<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: root.absoluteString + "/" + path) else { throw ProviderError.invalidResponse }
        var request = URLRequest(url: url); request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ProviderError.response(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func popular() async throws -> [MediaItem] {
        async let movie: Catalog = request("catalog/movie/top.json")
        async let series: Catalog = request("catalog/series/top.json")
        let (m, s) = try await (movie, series)
        return CatalogMerge.deduplicate(m.metas.map { $0.media(.movie) } + s.metas.map { $0.media(.series) })
    }
    func search(_ query: String) async throws -> [MediaItem] {
        // One path segment; slash and reserved characters cannot alter the resource.
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        async let movie: Catalog = request("catalog/movie/top/search=\(encoded).json")
        async let series: Catalog = request("catalog/series/top/search=\(encoded).json")
        let (m, s) = try await (movie, series)
        return CatalogMerge.deduplicate(m.metas.map { $0.media(.movie) } + s.metas.map { $0.media(.series) })
    }
    func documentaries(skip: Int = 0) async throws -> [MediaItem] {
        let result: Catalog = try await request("catalog/movie/top/genre=Documentary&skip=\(skip).json")
        return result.metas.map { $0.media(.movie) }.filter { ($0.rating ?? 0) >= 7.5 }
    }
    func details(_ item: MediaItem) async throws -> (MediaItem, [Episode]) {
        guard let imdb = item.imdbID else { return (item, []) }
        let result: Detail = try await request("meta/\(item.kind.rawValue)/\(imdb).json")
        let episodes = (result.meta.videos ?? []).filter { ($0.season ?? 0) > 0 }.map {
            Episode(id: ($0.season ?? 1) * 10000 + ($0.episode ?? 1), season: $0.season ?? 1, number: $0.episode ?? 1,
                    title: $0.title ?? $0.name ?? "Episode \($0.episode ?? 1)", synopsis: $0.overview ?? "", stillURL: $0.thumbnail)
        }
        return (result.meta.media(item.kind), episodes)
    }
    private struct Catalog: Decodable { var metas: [Meta] }
    private struct Detail: Decodable { var meta: Meta }
    private struct Meta: Decodable {
        var id: String; var name: String; var poster: String?; var background: String?
        var description: String?; var releaseInfo: String?; var year: String?
        var genres: [String]?; var runtime: String?; var imdbRating: String?
        var videos: [Video]?
        var trailerStreams: [Trailer]?
        var moviedb_id: Int?
        func media(_ kind: MediaKind) -> MediaItem {
            MediaItem(id: "\(kind.rawValue):\(id)", title: name, year: releaseInfo ?? year ?? "",
                kind: kind, synopsis: description ?? "", genres: genres ?? [],
                durationMinutes: runtime.flatMap { Int($0.split(separator: " ").first ?? "") },
                rating: imdbRating.flatMap(Double.init), posterURL: poster, backdropURL: background, imdbID: id,
                tmdbID: moviedb_id, ratingProvider: "IMDb via Cinemeta", trailerID: trailerStreams?.first?.ytId)
        }
    }
    private struct Trailer: Decodable { var ytId: String? }
    private struct Video: Decodable {
        var season: Int?; var episode: Int?; var title: String?; var name: String?
        var overview: String?; var thumbnail: String?
    }
}
