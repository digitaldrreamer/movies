import Foundation

public struct SourceOption: Identifiable, Equatable, Codable, Sendable {
    public var id: String { identity }
    public var identity: String
    public var title: String
    public var detail: String
    public var infoHash: String
    public var fileIndex: Int?
    public var trackers: [String]
    public var providers: [String]
    public var filename: String?
    public var size: Int64?

    public init?(hash: String, fileIndex: Int? = nil, title: String, detail: String = "",
                 provider: String, trackers: [String] = [], filename: String? = nil, size: Int64? = nil) {
        guard let normalized = TorrentIdentity.hex(hash), fileIndex.map({ $0 >= 0 }) ?? true else { return nil }
        self.infoHash = normalized; self.fileIndex = fileIndex
        self.identity = "btih:\(normalized):\(fileIndex.map(String.init) ?? "largest")"
        self.title = title; self.detail = detail; self.providers = [provider]
        self.trackers = trackers.filter { $0.hasPrefix("udp://") || $0.hasPrefix("https://") || $0.hasPrefix("http://") }
        self.filename = filename; self.size = size
    }
    public var magnet: String {
        var parts = URLComponents()
        parts.scheme = "magnet"
        parts.queryItems = [.init(name: "xt", value: "urn:btih:\(infoHash)")]
        parts.queryItems?.append(contentsOf: trackers.map { .init(name: "tr", value: $0) })
        return parts.string ?? "magnet:?xt=urn:btih:\(infoHash)"
    }
}

public enum TorrentIdentity {
    /// Both standard BTIH encodings identify the same twenty-byte digest.
    public static func hex(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count == 40, value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) { return value.lowercased() }
        guard value.count == 32 else { return nil }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        var bits: UInt32 = 0, count = 0, bytes: [UInt8] = []
        for character in value.uppercased().utf8 {
            guard let digit = alphabet.firstIndex(of: character) else { return nil }
            bits = (bits << 5) | UInt32(digit); count += 5
            if count >= 8 { count -= 8; bytes.append(UInt8((bits >> count) & 255)) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public struct SourceBatch: Sendable {
    public var sources: [SourceOption]
    public var failures: [String: String]
    public init(sources: [SourceOption] = [], failures: [String: String] = [:]) {
        self.sources = sources; self.failures = failures
    }
}

public enum SourceMerge {
    public static func deduplicate(_ sources: [SourceOption]) -> [SourceOption] {
        var result: [SourceOption] = [], positions: [String: Int] = [:]
        for source in sources {
            if let index = positions[source.identity] {
                for provider in source.providers where !result[index].providers.contains(provider) { result[index].providers.append(provider) }
                for tracker in source.trackers where !result[index].trackers.contains(tracker) { result[index].trackers.append(tracker) }
                if result[index].filename == nil { result[index].filename = source.filename }
                if result[index].size == nil { result[index].size = source.size }
            } else { positions[source.identity] = result.count; result.append(source) }
        }
        return result
    }
    public static func collect(providers: [String], onUpdate: (@Sendable (SourceBatch) async -> Void)? = nil, fetch: @escaping @Sendable (String) async throws -> [SourceOption]) async -> SourceBatch {
        await withTaskGroup(of: SourceBatch.self) { group in
            for provider in providers {
                group.addTask {
                    do { return SourceBatch(sources: try await fetch(provider)) }
                    catch { return SourceBatch(failures: [provider: error.localizedDescription]) }
                }
            }
            var all = SourceBatch()
            for await batch in group {
                all.sources += batch.sources
                all.failures.merge(batch.failures) { _, new in new }
                if let onUpdate {
                    await onUpdate(SourceBatch(sources: deduplicate(all.sources), failures: all.failures))
                }
            }
            // Stable output even when providers finish in a different order.
            all.sources.sort { lhs, rhs in
                let l = providers.firstIndex(of: lhs.providers[0]) ?? Int.max
                let r = providers.firstIndex(of: rhs.providers[0]) ?? Int.max
                return l == r ? lhs.identity < rhs.identity : l < r
            }
            all.sources = deduplicate(all.sources)
            return all
        }
    }
}

public enum CatalogMerge {
    public static func deduplicate(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { item in
            let key = item.imdbID.map { "\($0):\(item.kind.rawValue)" }
                ?? item.tmdbID.map { "tmdb:\($0):\(item.kind.rawValue)" } ?? item.id
            return seen.insert(key).inserted
        }
    }
}

/// Only unauthenticated peer-to-peer entries are admitted by free add-on adapters.
/// Debrid URLs, external players and subscription streams never enter this list.
public struct AddonStream: Decodable, Sendable {
    public var name: String?
    public var title: String?
    public var description: String?
    public var infoHash: String?
    public var fileIdx: Int?
    public var sources: [String]?
    public var behaviorHints: Hints?
    public struct Hints: Decodable, Sendable {
        public var filename: String?
        public var videoSize: Int64?
        public var notWebReady: Bool?
    }
    public func freeSource(provider: String) -> SourceOption? {
        guard let infoHash else { return nil }
        let label = [name, title, description].compactMap { $0 }.joined(separator: " ").lowercased()
        guard !["[rd", "[ad", "[pm", "debrid", "premiumize", "subscription required"].contains(where: label.contains) else { return nil }
        return SourceOption(hash: infoHash, fileIndex: fileIdx, title: name ?? "Peer-to-peer",
            detail: title ?? description ?? "", provider: provider,
            trackers: (sources ?? []).compactMap { $0.hasPrefix("tracker:") ? String($0.dropFirst(8)) : nil },
            filename: behaviorHints?.filename, size: behaviorHints?.videoSize)
    }
}
