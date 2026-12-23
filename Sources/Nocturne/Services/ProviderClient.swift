import Foundation
import NocturneCore

enum ProviderError: LocalizedError {
    case missingCredential(String), response(Int), invalidResponse
    var errorDescription: String? {
        switch self {
        case .missingCredential(let provider): return "Connect \(provider) in Settings to use this feature."
        case .response(let code):
            if code == 401 || code == 403 { return "The provider did not accept these credentials. Check the connection in Settings." }
            if code == 429 { return "The provider is receiving too many requests. Try again later." }
            return "The provider is unavailable (HTTP \(code))."
        case .invalidResponse: return "The provider returned an unreadable response."
        }
    }
}

struct TMDBClient {
    let token: String
    private func request<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        guard !token.isEmpty else { throw ProviderError.missingCredential("TMDB") }
        var url = URLComponents(string: "https://api.themoviedb.org/3/\(path)")!
        url.queryItems = query
        var request = URLRequest(url: url.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.response(response.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func popular() async throws -> [MediaItem] {
        async let movies: Page = request("movie/popular")
        async let series: Page = request("tv/popular")
        return try await movies.results.compactMap { $0.media(kind: .movie) } + series.results.compactMap { $0.media(kind: .series) }
    }
    func search(_ query: String) async throws -> [MediaItem] {
        let page: Page = try await request("search/multi", query: [.init(name: "query", value: query), .init(name: "include_adult", value: "false")])
        return page.results.compactMap { $0.media(kind: $0.media_type == "tv" ? .series : .movie) }
    }
    func details(_ item: MediaItem) async throws -> MediaItem {
        let resolved = try await resolve(item)
        guard let id = resolved.tmdbID else { return item }
        let path = "\(item.kind == .movie ? "movie" : "tv")/\(id)"
        let result: Entry = try await request(path, query: [.init(name: "append_to_response", value: "external_ids")])
        var output = result.media(kind: item.kind) ?? item
        output.id = item.id
        output.imdbID = result.imdb_id ?? result.external_ids?.imdb_id
        return output
    }
    func reviews(_ item: MediaItem) async throws -> [Review] {
        let resolved = try await resolve(item)
        guard let id = resolved.tmdbID else { return [] }
        let result: ReviewPage = try await request("\(item.kind == .movie ? "movie" : "tv")/\(id)/reviews")
        return result.results.map { Review(id: $0.id, author: $0.author, content: $0.content, rating: $0.author_details?.rating, url: URL(string: $0.url ?? "")) }
    }
    private func resolve(_ item: MediaItem) async throws -> MediaItem {
        if item.tmdbID != nil { return item }
        guard let imdb = item.imdbID else { return item }
        let found: Find = try await request("find/\(imdb)", query: [.init(name: "external_source", value: "imdb_id")])
        var output = (item.kind == .movie ? found.movie_results.first : found.tv_results.first)?.media(kind: item.kind) ?? item
        output.id = item.id; output.imdbID = imdb
        return output
    }
    func trailer(_ item: MediaItem) async throws -> String? {
        let resolved = try await resolve(item)
        guard let id = resolved.tmdbID else { return nil }
        let page: Videos = try await request("\(item.kind == .movie ? "movie" : "tv")/\(id)/videos")
        return page.results.filter { $0.site == "YouTube" && $0.type == "Trailer" }
            .sorted { ($0.official ?? false) && !($1.official ?? false) }.first?.key
    }
    private struct Videos: Decodable {
        var results: [Video]
        struct Video: Decodable { var site: String; var type: String; var key: String; var official: Bool? }
    }
    private struct Find: Decodable { var movie_results: [Entry]; var tv_results: [Entry] }
    func episodes(_ item: MediaItem, season: Int = 1) async throws -> [Episode] {
        guard let id = item.tmdbID else { return [] }
        let result: Season = try await request("tv/\(id)/season/\(season)")
        return result.episodes.map { Episode(id: $0.id, season: season, number: $0.episode_number, title: $0.name,
            synopsis: $0.overview ?? "", runtime: $0.runtime, stillURL: $0.still_path.map { "https://image.tmdb.org/t/p/w780\($0)" }) }
    }
    private struct Page: Decodable { let results: [Entry] }
    private struct Entry: Decodable {
        let id: Int
        let title: String?
        let name: String?
        let media_type: String?
        let overview: String?
        let release_date: String?
        let first_air_date: String?
        let poster_path: String?
        let backdrop_path: String?
        let vote_average: Double?
        let vote_count: Int?
        let runtime: Int?
        let genre_ids: [Int]?
        let genres: [Genre]?
        let imdb_id: String?
        let external_ids: ExternalIDs?
        func media(kind: MediaKind) -> MediaItem? {
            guard media_type != "person", let title = title ?? name else { return nil }
            let names = genres?.map(\.name) ?? (genre_ids ?? []).compactMap { TMDBClient.genreNames[$0] }
            return MediaItem(id: "\(kind == .movie ? "movie" : "tv"):\(id)", title: title,
                year: String((release_date ?? first_air_date ?? "").prefix(4)), kind: kind, synopsis: overview ?? "",
                genres: names, durationMinutes: runtime, rating: vote_average, ratingCount: vote_count ?? 0,
                posterURL: poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" },
                backdropURL: backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" }, imdbID: imdb_id,
                tmdbID: id, ratingProvider: "TMDB")
        }
    }
    private struct Genre: Decodable { let id: Int; let name: String }
    private struct ExternalIDs: Decodable { let imdb_id: String? }
    private struct ReviewPage: Decodable { let results: [ReviewEntry] }
    private struct ReviewEntry: Decodable {
        let id: String; let author: String; let content: String; let author_details: Author?; let url: String?
        struct Author: Decodable { let rating: Double? }
    }
    private struct Season: Decodable { let episodes: [EpisodeEntry] }
    private struct EpisodeEntry: Decodable { let id: Int; let episode_number: Int; let name: String; let overview: String?; let runtime: Int?; let still_path: String? }
    static let genreNames = [28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama", 10751: "Family", 14: "Fantasy", 27: "Horror", 9648: "Mystery", 10749: "Romance", 878: "Science fiction", 53: "Thriller", 10765: "Sci-fi & fantasy"]
}

struct SubtitleResult: Identifiable {
    var id: String
    var language: String
    var release: String
    var hearingImpaired: Bool
    var downloads: Int
    var fileID: Int
}

struct OpenSubtitlesClient {
    let key: String
    let token: String
    private func request<T: Decodable>(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard !key.isEmpty else { throw ProviderError.missingCredential("OpenSubtitles") }
        var url = URLComponents(string: "https://api.opensubtitles.com/api/v1/\(path)")!
        url.queryItems = query
        var request = URLRequest(url: url.url!)
        request.httpMethod = body == nil ? "GET" : "POST"; request.httpBody = body; request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: "Api-Key")
        request.setValue("Nocturne v0.1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.response(response.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func search(title: String, imdbID: String?, language: String) async throws -> [SubtitleResult] {
        var query = [URLQueryItem(name: "languages", value: language)]
        if let imdbID { query.append(.init(name: "imdb_id", value: imdbID.replacingOccurrences(of: "tt", with: ""))) }
        else { query.append(.init(name: "query", value: title)) }
        let result: Search = try await request("subtitles", query: query)
        return result.data.compactMap { item in
            guard let file = item.attributes.files.first else { return nil }
            return SubtitleResult(id: item.id, language: item.attributes.language, release: item.attributes.release ?? file.file_name ?? "Subtitle",
                hearingImpaired: item.attributes.hearing_impaired ?? false, downloads: item.attributes.download_count ?? 0, fileID: file.file_id)
        }
    }
    func download(_ result: SubtitleResult) async throws -> URL {
        let response: Download = try await request("download", body: JSONSerialization.data(withJSONObject: ["file_id": result.fileID]))
        guard let url = URL(string: response.link), url.scheme == "https" else { throw ProviderError.invalidResponse }
        let (data, networkResponse) = try await URLSession.shared.data(from: url)
        guard let http = networkResponse as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count < 10_000_000 else { throw ProviderError.invalidResponse }
        let directory = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Nocturne/Subtitles", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(result.fileID).srt")
        try data.write(to: file, options: .atomic)
        return file
    }
    private struct Search: Decodable { let data: [Item] }
    private struct Item: Decodable { let id: String; let attributes: Attributes }
    private struct Attributes: Decodable { let language: String; let release: String?; let hearing_impaired: Bool?; let download_count: Int?; let files: [File] }
    private struct File: Decodable { let file_id: Int; let file_name: String? }
    private struct Download: Decodable { let link: String }
}
