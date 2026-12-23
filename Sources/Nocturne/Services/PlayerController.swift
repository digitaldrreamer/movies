import SwiftUI
import AppKit
import AVFoundation
import AVKit
import OpenGL.GL3
import CMediaBridge
import NocturneCore

enum PlaybackError: LocalizedError {
    case nativePlayerRequired, renderFailed, noVideoFile, engineMissing, engineFailed(String)
    var errorDescription: String? {
        switch self {
        case .nativePlayerRequired: return "This source needs the bundled native player. Rebuild with the media libraries, or open a supported local video."
        case .renderFailed: return "The native video surface could not start. Choose another file or source."
        case .noVideoFile: return "This torrent does not contain a supported video file."
        case .engineMissing: return "The torrent engine is missing from this build. Local files and direct video URLs are still available."
        case .engineFailed(let detail): return detail
        }
    }
}

@MainActor
final class PlayerController: ObservableObject {
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var paused = false
    @Published var buffering = false
    @Published var volume = 80.0
    @Published var speed = 1.0
    @Published var subtitleOffset = 0.0
    @Published var subtitleName = "Off"
    @Published var subtitleText = ""
    @Published var failure: String?
    @Published var audioTracks: [(id: Int, title: String)] = []
    @Published var selectedAudioID = 0
    @Published var usingMPV = false
    @Published var sessionID = UUID()
    let avPlayer = AVPlayer()
    var mpv: OpaquePointer?
    var onProgress: ((Double, Double) -> Void)?
    private var timer: Timer?
    private var pendingURL: URL?
    private var pendingHeaders: [String: String] = [:]
    private var pendingSeek: Double?
    private var cues: [SubtitleText.Cue] = []
    private var glAttached = false

    static var libraryPath: String? {
        let candidates = [
            Bundle.main.privateFrameworksURL?.appendingPathComponent("libmpv.2.dylib").path,
            Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/libmpv.2.dylib").path,
            ProcessInfo.processInfo.environment["NOCTURNE_MPV_LIBRARY"],
            "/opt/homebrew/lib/libmpv.2.dylib", "/usr/local/lib/libmpv.2.dylib"
        ].compactMap { $0 }
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }
    func open(_ url: URL, headers: [String: String] = [:], resumeAt: Double = 0) throws {
        stop()
        if let old = mpv, !glAttached { nc_player_destroy(old) }
        mpv = nil; glAttached = false; sessionID = UUID()
        failure = nil; paused = false; buffering = true; pendingSeek = resumeAt > 0 ? resumeAt : nil
        if let path = Self.libraryPath, let handle = nc_player_create(path) {
            mpv = handle; usingMPV = true; pendingURL = url; pendingHeaders = headers
            _ = nc_player_set_double(handle, "volume", volume)
            _ = nc_player_set_double(handle, "speed", speed)
        } else {
            guard headers.isEmpty else { throw PlaybackError.nativePlayerRequired }
            usingMPV = false
            avPlayer.replaceCurrentItem(with: AVPlayerItem(url: url))
            avPlayer.volume = Float(volume / 100)
            avPlayer.play()
            avPlayer.rate = Float(speed)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func surfaceReady() {
        glAttached = true
        if let url = pendingURL {
            if !pendingHeaders.isEmpty { command(["set", "http-header-fields", pendingHeaders.map { "\($0.key): \($0.value)" }.joined(separator: ",")]) }
            command(["loadfile", url.absoluteString, "replace"])
            pendingURL = nil
        }
    }
    func renderFailure() { failure = PlaybackError.renderFailed.localizedDescription; buffering = false }
    func stop() {
        timer?.invalidate(); timer = nil
        avPlayer.pause(); avPlayer.replaceCurrentItem(with: nil)
        // The surface is dismantled before its handle is released by releaseMPV().
        if let mpv {
            _ = nc_player_set_flag(mpv, "pause", 1)
            if !glAttached { nc_player_destroy(mpv); self.mpv = nil }
        }
        pendingURL = nil; pendingHeaders = [:]; pendingSeek = nil
        position = 0; duration = 0; cues = []; subtitleText = ""; subtitleName = "Off"; buffering = false
        subtitleOffset = 0; audioTracks = []; selectedAudioID = 0
    }
    func releaseMPV(_ handle: OpaquePointer) {
        if mpv == handle { mpv = nil; glAttached = false }
        nc_player_destroy(handle)
    }
    func togglePause() {
        paused.toggle()
        if let mpv { _ = nc_player_set_flag(mpv, "pause", paused ? 1 : 0) }
        else { if paused { avPlayer.pause() } else { avPlayer.rate = Float(speed) } }
    }
    func seek(_ value: Double) {
        let bounded = max(0, min(duration > 0 ? duration : value, value))
        if mpv != nil { command(["seek", String(bounded), "absolute+exact"]) }
        else { avPlayer.seek(to: CMTime(seconds: bounded, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        position = bounded
    }
    func seekRelative(_ seconds: Double) { seek(position + seconds) }
    func setVolume(_ value: Double) {
        volume = max(0, min(100, value))
        if let mpv { _ = nc_player_set_double(mpv, "volume", volume) }
        else { avPlayer.volume = Float(volume / 100) }
    }
    func setSpeed(_ value: Double) {
        speed = value
        if let mpv { _ = nc_player_set_double(mpv, "speed", value) }
        else if !paused { avPlayer.rate = Float(value) }
    }
    func setOffset(_ value: Double) {
        subtitleOffset = value
        if let mpv { _ = nc_player_set_double(mpv, "sub-delay", value) }
    }
    func chooseAudio(_ id: Int) { selectedAudioID = id; command(["set", "aid", String(id)]) }
    func loadSubtitles(_ url: URL) throws {
        subtitleName = url.deletingPathExtension().lastPathComponent
        if mpv != nil { command(["sub-add", url.path, "select"]) }
        else {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { throw ProviderError.invalidResponse }
            cues = SubtitleText.parseSRT(text)
            guard !cues.isEmpty else { throw PlaybackError.engineFailed("This subtitle format needs the native mpv player. Choose an SRT subtitle file.") }
        }
    }
    func subtitlesOff() { command(["set", "sid", "no"]); cues = []; subtitleText = ""; subtitleName = "Off" }
    func command(_ values: [String]) {
        guard let mpv else { return }
        let allocated = values.map { strdup($0) }
        defer { allocated.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = allocated.map { $0.map { UnsafePointer<CChar>($0) } }
        pointers.append(nil)
        _ = pointers.withUnsafeBufferPointer { nc_player_command(mpv, $0.baseAddress) }
    }
    private func tick() {
        if let mpv {
            position = nc_player_get_double(mpv, "time-pos")
            duration = nc_player_get_double(mpv, "duration")
            paused = nc_player_get_flag(mpv, "pause") != 0
            buffering = nc_player_get_flag(mpv, "paused-for-cache") != 0 || duration == 0
            if let raw = nc_player_copy_string(mpv, "track-list") {
                defer { nc_player_free_string(mpv, raw) }
                if let data = String(cString: raw).data(using: .utf8),
                   let tracks = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    audioTracks = tracks.filter { $0["type"] as? String == "audio" }.compactMap {
                        guard let id = $0["id"] as? Int else { return nil }
                        return (id: id, title: ($0["title"] as? String) ?? ($0["lang"] as? String) ?? "Audio \(id)")
                    }
                }
            }
        } else {
            if let error = avPlayer.currentItem?.error { failure = error.localizedDescription; buffering = false }
            let p = avPlayer.currentTime().seconds, d = avPlayer.currentItem?.duration.seconds ?? 0
            position = p.isFinite ? max(0,p) : 0; duration = d.isFinite ? max(0,d) : 0
            buffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
            subtitleText = cues.first { position - subtitleOffset >= $0.start && position - subtitleOffset < $0.end }?.text ?? ""
        }
        if duration > 0, let value = pendingSeek { pendingSeek = nil; seek(value) }
        onProgress?(position, duration)
    }
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00" }
        let value = max(0, Int(seconds))
        return value >= 3600 ? String(format: "%02d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%02d:%02d", value / 60, value % 60)
    }
}

struct NativeVideoSurface: NSViewRepresentable {
    @ObservedObject var player: PlayerController
    func makeNSView(context: Context) -> NSView {
        if player.usingMPV {
            if let surface = MPVSurface(player: player) { return surface }
            player.renderFailure()
            return NSView()
        }
        let view = AVPlayerView()
        view.player = player.avPlayer; view.controlsStyle = .none; view.videoGravity = .resizeAspect
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        if let mpv = view as? MPVSurface { mpv.tearDown() }
        if let av = view as? AVPlayerView { av.player = nil }
    }
}

@MainActor
final class MPVSurface: NSOpenGLView {
    private weak var player: PlayerController?
    private let handle: OpaquePointer?
    private var attached = false
    private var released = false
    private static let glLibrary = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_LAZY)
    init?(player: PlayerController) {
        self.player = player
        self.handle = player.mpv
        let attributes: [NSOpenGLPixelFormatAttribute] = [
            UInt32(NSOpenGLPFAOpenGLProfile), UInt32(NSOpenGLProfileVersion3_2Core),
            UInt32(NSOpenGLPFAAccelerated), UInt32(NSOpenGLPFADoubleBuffer), UInt32(NSOpenGLPFAColorSize), 24, 0
        ]
        let format = NSOpenGLPixelFormat(attributes: attributes)
        super.init(frame: .zero, pixelFormat: format)
        wantsBestResolutionOpenGLSurface = true
    }
    required init?(coder: NSCoder) { fatalError("Not used") }
    override func prepareOpenGL() {
        super.prepareOpenGL()
        guard let context = openGLContext, let mpv = handle, !attached, !released else { return }
        context.makeCurrentContext()
        var interval: GLint = 1; context.setValues(&interval, for: .swapInterval)
        let result = nc_player_attach_gl(mpv, { _, name in dlsym(MPVSurface.glLibrary, name) }, nil)
        guard result >= 0 else { player?.renderFailure(); return }
        attached = true
        nc_player_set_redraw(mpv, { opaque in
            guard let opaque else { return }
            let view = Unmanaged<MPVSurface>.fromOpaque(opaque).takeUnretainedValue()
            DispatchQueue.main.async { [weak view] in view?.needsDisplay = true }
        }, Unmanaged.passUnretained(self).toOpaque())
        player?.surfaceReady()
    }
    override func reshape() { super.reshape(); openGLContext?.update(); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        guard attached, !released, let mpv = handle else { return }
        openGLContext?.makeCurrentContext()
        let size = convertToBacking(bounds).size
        nc_player_draw(mpv, Int32(size.width), Int32(size.height))
        openGLContext?.flushBuffer()
    }
    func tearDown() {
        guard !released else { return }
        if attached, let mpv = handle {
            openGLContext?.makeCurrentContext(); nc_player_set_redraw(mpv, nil, nil); nc_player_detach_gl(mpv)
        }
        attached = false; released = true
        if let handle { player?.releaseMPV(handle) }
    }
}
