import Foundation

public enum PlaybackSource: Equatable, Sendable {
    case file(URL)
    case remote(URL)
    case magnet(String)
    case torrentFile(URL)

    public static func parse(_ text: String) throws -> PlaybackSource {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw SourceError.empty }
        if value.lowercased().hasPrefix("magnet:") {
            guard let components = URLComponents(string: value),
                  components.scheme?.lowercased() == "magnet",
                  let hash = components.queryItems?.first(where: { $0.name == "xt" })?.value,
                  hash.lowercased().hasPrefix("urn:btih:") else { throw SourceError.invalidMagnet }
            let digest = String(hash.dropFirst(9))
            let validHex = digest.count == 40 && digest.allSatisfy { $0.isHexDigit }
            let validBase32 = digest.count == 32 && digest.uppercased().allSatisfy { "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".contains($0) }
            guard validHex || validBase32 else { throw SourceError.invalidMagnet }
            return .magnet(value)
        }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { throw SourceError.invalidURL }
        if scheme == "file" { return url.pathExtension.lowercased() == "torrent" ? .torrentFile(url) : .file(url) }
        guard scheme == "https" || scheme == "http", url.host != nil, url.user == nil, url.password == nil else {
            throw SourceError.unsupportedScheme
        }
        return .remote(url)
    }
}

public enum SourceError: LocalizedError, Equatable {
    case empty, invalidURL, invalidMagnet, unsupportedScheme
    public var errorDescription: String? {
        switch self {
        case .empty: return "Enter a video URL or magnet link."
        case .invalidURL: return "Enter a complete URL, including https://."
        case .invalidMagnet: return "This magnet link does not contain a valid BitTorrent info hash."
        case .unsupportedScheme: return "Use an HTTP or HTTPS video URL, a magnet link, or choose a local file."
        }
    }
}

public enum SubtitleText {
    /// Native AVPlayer cannot attach arbitrary SRT files. The UI uses timed cues for
    /// AVPlayer, while mpv receives the original subtitle file.
    public struct Cue: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var text: String
    }
    public static func parseSRT(_ source: String) -> [Cue] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return normalized.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.components(separatedBy: "\n")
            guard let i = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let parts = lines[i].components(separatedBy: "-->")
            guard parts.count == 2, let start = timestamp(parts[0]), let end = timestamp(parts[1]), end > start else { return nil }
            let text = lines.dropFirst(i + 1).joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : Cue(start: start, end: end, text: text)
        }.sorted { $0.start < $1.start }
    }
    private static func timestamp(_ raw: String) -> Double? {
        let value = raw.trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? ""
        let parts = value.replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3, parts[0] >= 0, parts[1] >= 0, parts[1] < 60, parts[2] >= 0, parts[2] < 60 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}
