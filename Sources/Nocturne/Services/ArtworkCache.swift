import Foundation
import AppKit
import CryptoKit

enum ArtworkCache {
    static func file(for url: URL) -> URL? {
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent("Nocturne/Artwork").appendingPathComponent(hash + ".image")
    }
    static func cached(_ url: URL) -> NSImage? {
        file(for: url).flatMap { NSImage(contentsOf: $0) }
    }
    static func fetch(_ url: URL) async -> Data? {
        guard url.scheme == "https" || url.scheme == "http" else { return nil }
        var request = URLRequest(url: url); request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= 8_000_000, http.mimeType?.hasPrefix("image/") == true else { return nil }
        if let path = file(for: url) {
            try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: path, options: .atomic)
        }
        return data
    }
}

