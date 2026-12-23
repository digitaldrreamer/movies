import Foundation

public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case movie, series
}

public struct LocalVideo: Codable, Identifiable, Sendable {
    public var id: String { item.id }
    public var item: MediaItem
    public var path: String
    public var complete: Bool?
    public var torrentPath: String?
    public var fileIndex: Int?
    public var isComplete: Bool { complete != false }
    public init(item: MediaItem, path: String, complete: Bool = true, torrentPath: String? = nil, fileIndex: Int? = nil) {
        self.item = item; self.path = path; self.complete = complete; self.torrentPath = torrentPath; self.fileIndex = fileIndex
    }
}

public struct MediaItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var year: String
    public var kind: MediaKind
    public var synopsis: String
    public var genres: [String]
    public var durationMinutes: Int?
    public var rating: Double?
    public var ratingCount: Int
    public var posterURL: String?
    public var backdropURL: String?
    public var artwork: Int
    public var imdbID: String?
    public var tmdbID: Int?
    public var isPreview: Bool
    public var ratingProvider: String?
    public var trailerID: String?
    public var youtubeID: String?
    public var publisher: String?

    public init(id: String, title: String, year: String = "", kind: MediaKind = .movie,
                synopsis: String = "", genres: [String] = [], durationMinutes: Int? = nil,
                rating: Double? = nil, ratingCount: Int = 0, posterURL: String? = nil,
                backdropURL: String? = nil, artwork: Int = 0, imdbID: String? = nil,
                tmdbID: Int? = nil, isPreview: Bool = false, ratingProvider: String? = nil,
                trailerID: String? = nil, youtubeID: String? = nil, publisher: String? = nil) {
        self.id = id; self.title = title; self.year = year; self.kind = kind
        self.synopsis = synopsis; self.genres = genres; self.durationMinutes = durationMinutes
        self.rating = rating; self.ratingCount = ratingCount; self.posterURL = posterURL
        self.backdropURL = backdropURL; self.artwork = artwork; self.imdbID = imdbID
        self.tmdbID = tmdbID; self.isPreview = isPreview; self.ratingProvider = ratingProvider
        self.trailerID = trailerID; self.youtubeID = youtubeID; self.publisher = publisher
    }

    public var runtime: String {
        guard let durationMinutes, durationMinutes > 0 else { return kind == .series ? "Series" : "Film" }
        return "\(durationMinutes / 60)h \(durationMinutes % 60)m"
    }
}

public struct Profile: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var avatar: Int
    public init(id: String = UUID().uuidString, name: String, avatar: Int = 0) {
        self.id = id; self.name = name; self.avatar = avatar
    }
}

public struct ViewingProgress: Codable, Equatable, Sendable {
    public var profileID: String
    public var mediaID: String
    public var position: Double
    public var duration: Double
    public var updatedAt: Date
    public init(profileID: String, mediaID: String, position: Double, duration: Double, updatedAt: Date = Date()) {
        self.profileID = profileID; self.mediaID = mediaID
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.position = position.isFinite ? max(0, min(position, self.duration > 0 ? self.duration : position)) : 0
        self.updatedAt = updatedAt
    }
    public var fraction: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    public var isComplete: Bool { fraction >= 0.95 }
    public var remainingMinutes: Int { Int(ceil(max(0, duration - position) / 60)) }
}

public struct Review: Identifiable, Sendable {
    public var id: String
    public var author: String
    public var content: String
    public var rating: Double?
    public var url: URL?
    public init(id: String, author: String, content: String, rating: Double? = nil, url: URL? = nil) {
        self.id = id; self.author = author; self.content = content; self.rating = rating; self.url = url
    }
}

public struct Episode: Identifiable, Sendable {
    public var id: Int
    public var season: Int
    public var number: Int
    public var title: String
    public var synopsis: String
    public var runtime: Int?
    public var stillURL: String?
    public init(id: Int, season: Int, number: Int, title: String, synopsis: String = "", runtime: Int? = nil, stillURL: String? = nil) {
        self.id = id; self.season = season; self.number = number; self.title = title
        self.synopsis = synopsis; self.runtime = runtime; self.stillURL = stillURL
    }
}

