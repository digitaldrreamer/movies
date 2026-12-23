import Foundation
import Darwin
import NocturneCore

@MainActor
final class TorrentController: ObservableObject {
    @Published var status = ""
    @Published var peers = 0
    @Published var downloadedBytes: Int64 = 0
    var onComplete: ((URL) -> Void)?
    var onBuffered: ((URL, URL, Int) -> Void)?
    private var process: Process?
    private var base: URL?
    private var credential = ""
    private var torrentID: Int?
    private var statsTask: Task<Void, Never>?
    var headers: [String: String] { ["Authorization": "Basic " + Data(credential.utf8).base64EncodedString()] }

    static func cacheDirectory() throws -> URL {
        let url = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Nocturne/Torrents")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    func prepare(_ source: PlaybackSource, selectedFile: Int?, downloadMB: Int, uploadMB: Int, cacheGB: Int) async throws -> URL {
        stop()
        var succeeded = false
        defer { if !succeeded { stop() } }
        let bundledHelper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rqbit")
        let executable = FileManager.default.isExecutableFile(atPath: bundledHelper.path)
            ? bundledHelper
            : AppResources.bundle.url(forResource: "rqbit", withExtension: nil, subdirectory: "Resources")
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw PlaybackError.engineMissing
        }
        let cache = try Self.cacheDirectory()
        let port = try freePort()
        base = URL(string: "http://127.0.0.1:\(port)")!
        credential = "nocturne:\(UUID().uuidString)"
        let child = Process()
        child.executableURL = executable
        var arguments = ["--http-api-listen-addr", "127.0.0.1:\(port)", "--disable-upnp-port-forward",
                         "--disable-lsd", "--disable-dht-persistence", "--listen-port", "0", "--umask", "077"]
        if downloadMB > 0 { arguments += ["--ratelimit-download", String(downloadMB * 1_000_000)] }
        if uploadMB > 0 { arguments += ["--ratelimit-upload", String(uploadMB * 1_000_000)] }
        child.arguments = arguments + ["server", "start", "--disable-persistence", cache.path]
        var environment = ProcessInfo.processInfo.environment
        environment["RQBIT_HTTP_BASIC_AUTH_USERPASS"] = credential
        child.environment = environment
        child.standardOutput = FileHandle.nullDevice; child.standardError = FileHandle.nullDevice
        try child.run(); process = child
        status = "Starting the local torrent engine."
        var ready = false
        for _ in 0..<50 {
            try Task.checkCancellation()
            guard child.isRunning else { throw PlaybackError.engineFailed("The torrent engine could not start. Check the bundled rqbit version.") }
            if (try? await request(path: "", method: "GET", timeout: 0.3)) != nil { ready = true; break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard ready else { throw PlaybackError.engineFailed("The local torrent engine did not become ready.") }
        status = "Finding the files in this torrent."
        let payload: Data
        switch source {
        case .magnet(let link): payload = Data(link.utf8)
        case .torrentFile(let url): payload = try Data(contentsOf: url)
        default: throw SourceError.invalidMagnet
        }
        let data = try await request(path: "torrents", method: "POST", body: payload, timeout: 20, query: [.init(name: "list_only", value: "true")])
        guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let details = result["details"] as? [String: Any],
              let files = details["files"] as? [[String: Any]] else { throw ProviderError.invalidResponse }
        let extensions: Set<String> = ["mkv", "mp4", "m4v", "avi", "mov", "webm", "ts", "m2ts"]
        let candidates = files.enumerated().filter { extensions.contains((($0.element["name"] as? String) ?? "").split(separator: ".").last.map { String($0).lowercased() } ?? "") }
        let index: Int
        if let selectedFile {
            guard candidates.contains(where: { $0.offset == selectedFile }) else { throw PlaybackError.noVideoFile }
            index = selectedFile
        }
        else if let largest = candidates.max(by: { ($0.element["length"] as? Int64 ?? 0) < ($1.element["length"] as? Int64 ?? 0) }) { index = largest.offset }
        else { throw PlaybackError.noVideoFile }
        let size = files[index]["length"] as? Int64 ?? 0
        let hashFolder = (details["info_hash"] as? String) ?? UUID().uuidString
        let subfolder = hashFolder.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let prospective = cache.appendingPathComponent(subfolder).appendingPathComponent((files[index]["name"] as? String) ?? "")
        let existing = (try? prospective.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
        let additional = max(0, size - Int64(existing))
        let enumerator = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: [.skipsHiddenFiles])
        var used: Int64 = 0
        while let file = enumerator?.nextObject() as? URL { used += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
        guard used + additional <= Int64(cacheGB) * 1_000_000_000 else { throw PlaybackError.engineFailed("This source would exceed your torrent cache budget. Choose a smaller source or clear the cache in Settings.") }
        let capacity = try cache.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard capacity > additional + 512_000_000 else { throw PlaybackError.engineFailed("There isn't enough free disk space for this source. Choose a smaller file or clear the torrent cache in Settings.") }
        let added = try await request(path: "torrents", method: "POST", body: payload, timeout: 20,
            query: [.init(name: "only_files", value: String(index)), .init(name: "sub_folder", value: subfolder), .init(name: "overwrite", value: "true")])
        guard let response = try JSONSerialization.jsonObject(with: added) as? [String: Any], let id = response["id"] as? Int else { throw ProviderError.invalidResponse }
        torrentID = id
        let name = (files[index]["name"] as? String) ?? ""
        let output = (response["output_folder"] as? String).map { URL(fileURLWithPath: $0) } ?? cache.appendingPathComponent(subfolder)
        let completedURL = output.appendingPathComponent(name).standardizedFileURL
        guard completedURL.path.hasPrefix(cache.path + "/") else { throw ProviderError.invalidResponse }
        let metadataURL = output.appendingPathComponent("source.torrent")
        let metadata = try await request(path: "torrents/\(id)/metadata", method: "GET")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try metadata.write(to: metadataURL, options: .atomic)
        status = "Connected. The player will buffer the selected file."
        statsTask = Task {
            var completionRecorded = false
            var bufferRecorded = false
            while !Task.isCancelled {
                if let data = try? await request(path: "torrents/\(id)/stats/v1", method: "GET"),
                   let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    downloadedBytes = (object["progress_bytes"] as? Int64) ?? 0
                    if downloadedBytes > 65_536, !bufferRecorded, let file = try? FileHandle(forReadingFrom: completedURL) {
                        let prefix = (try? file.read(upToCount: 16)) ?? Data()
                        try? file.close()
                        if !prefix.isEmpty && prefix.contains(where: { $0 != 0 }) {
                            bufferRecorded = true; onBuffered?(completedURL, metadataURL, index)
                        }
                    }
                    if object["finished"] as? Bool == true, !completionRecorded, FileManager.default.fileExists(atPath: completedURL.path) {
                        completionRecorded = true; onComplete?(completedURL)
                    }
                    if let live = object["live"] as? [String: Any], let stats = live["snapshot"] as? [String: Any], let ps = stats["peer_stats"] as? [String: Any] {
                        peers = ps["live"] as? Int ?? 0
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        succeeded = true
        return base!.appendingPathComponent("torrents/\(id)/stream/\(index)")
    }
    func stop() {
        statsTask?.cancel(); statsTask = nil
        if let process, process.isRunning { process.terminate() }
        process = nil; base = nil; torrentID = nil; credential = ""; peers = 0; downloadedBytes = 0; status = ""; onComplete = nil; onBuffered = nil
    }
    private func request(path: String, method: String, body: Data? = nil, contentType: String = "text/plain", timeout: Double = 10, query: [URLQueryItem] = []) async throws -> Data {
        guard let base else { throw PlaybackError.engineFailed("The local engine is not running.") }
        var components = URLComponents(url: path.isEmpty ? base : base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method; request.httpBody = body; request.timeoutInterval = timeout
        request.setValue(headers["Authorization"], forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw PlaybackError.engineFailed("The torrent engine could not open this source. Choose another source or check your connection.")
        }
        return data
    }
    private func freePort() throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PlaybackError.engineFailed("Could not reserve a local engine port.") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1"); address.sin_port = 0
        let result = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard result == 0 else { throw PlaybackError.engineFailed("Could not reserve a local engine port.") }
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &size) } }
        return UInt16(bigEndian: address.sin_port)
    }
}
