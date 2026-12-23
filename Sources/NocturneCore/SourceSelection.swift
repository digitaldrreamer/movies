import Foundation

public enum ViewingQuality: String, Codable, CaseIterable, Sendable {
    case auto = "Auto", uhd = "4K", fullHD = "1080p", hd = "720p"
    public var height: Int? { switch self { case .auto: return nil; case .uhd: return 2160; case .fullHD: return 1080; case .hd: return 720 } }
}

public extension SourceOption {
    var reportedHeight: Int? {
        let label = (title + " " + detail + " " + (filename ?? "")).lowercased()
        if label.range(of: #"\b(2160p|4k|uhd)\b"#, options: .regularExpression) != nil { return 2160 }
        if label.contains("1080p") || label.contains("1080i") { return 1080 }
        if label.contains("720p") { return 720 }
        if label.contains("480p") { return 480 }
        return nil
    }
    var reportedPeers: Int? {
        guard let range = detail.range(of: #"👤\s*([0-9]+)"#, options: .regularExpression) else { return nil }
        return Int(detail[range].filter(\.isNumber))
    }
}

public enum SourceSelection {
    /// Reported peers help rank candidates; only playback establishes actual health.
    public static func rank(_ sources: [SourceOption], quality: ViewingQuality) -> [SourceOption] {
        let candidates = sources.filter { quality.height == nil || $0.reportedHeight == quality.height }
        return candidates.sorted { lhs, rhs in
            let a = score(lhs, quality: quality), b = score(rhs, quality: quality)
            return a == b ? lhs.identity < rhs.identity : a > b
        }
    }
    private static func score(_ source: SourceOption, quality: ViewingQuality) -> Int {
        let peers = source.reportedPeers ?? 0
        let availability = min(100, peers) * 3 + (peers > 0 ? 200 : 0)
        let target = quality.height ?? 1080
        let qualityScore = source.reportedHeight.map { $0 == target ? 180 : $0 > target ? 90 : 30 } ?? 0
        let codec = (source.title + source.detail + (source.filename ?? "")).lowercased()
        return availability + qualityScore + (codec.contains("264") ? 15 : 0) + min(20, source.providers.count * 5)
    }
}
