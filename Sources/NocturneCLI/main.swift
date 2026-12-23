import Foundation
import NocturneCore

do {
    let command = CommandLine.arguments.dropFirst().first ?? "help"
    switch command {
    case "doctor":
        let url = try LocalDatabase.defaultURL()
        let result: [String: Any] = [
            "app": "Nocturne", "architecture": "Native SwiftUI + local services",
            "databaseExists": FileManager.default.fileExists(atPath: url.path),
            "databasePath": url.path, "hostedBackendRequired": false,
            "engines": ["mpv": "Bundled or user-installed libmpv", "torrent": "Bundled rqbit executable"]
        ]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    case "validate-source":
        guard CommandLine.arguments.count > 2 else { throw SourceError.empty }
        let source = try PlaybackSource.parse(CommandLine.arguments[2])
        switch source {
        case .file: print("local-video")
        case .torrentFile: print("torrent-file")
        case .remote: print("direct-video")
        case .magnet: print("magnet")
        }
    default:
        print("nocturne-cli doctor\nnocturne-cli validate-source <URL-or-magnet>")
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
