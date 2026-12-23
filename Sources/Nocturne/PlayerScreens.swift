import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NocturneCore

struct PlayerScreen: View {
    @ObservedObject var player: PlayerController
    @EnvironmentObject private var model: AppModel
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.cinemaReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            let layout = WindowLayout(width: geo.size.width, height: geo.size.height)
            let scale = layout.scale
            ZStack {
                Color.black
                NativeVideoSurface(player: player).id(player.sessionID)
                if !player.subtitleText.isEmpty {
                    VStack { Spacer(); Text(player.subtitleText).font(.system(size: 32 * scale, weight: .medium))
                        .multilineTextAlignment(.center).padding(10).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                        .padding(.bottom, controls ? 240 * scale : 65 * scale)
                    }.allowsHitTesting(false)
                }
                if controls || player.paused {
                    playerControls.frame(width: layout.canvasWidth, height: layout.canvasHeight)
                        .scaleEffect(scale).frame(width: geo.size.width, height: geo.size.height).transition(.opacity)
                }
                if player.buffering {
                    VStack(spacing: 20) {
                        ProgressView().controlSize(.large).tint(.white)
                        Text("Buffering…").font(.system(size: 22)).foregroundStyle(Cinema.text)
                    }.padding(35).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 20))
                }
                if let failure = player.failure {
                    VStack(spacing: 24) {
                        DisplayTitle(text: "Couldn't start this film.", size: 36)
                        Text(failure).font(.system(size: 20)).foregroundStyle(Cinema.muted).multilineTextAlignment(.center)
                        CinemaAction(title: "Back to browsing", icon: "arrow.left", compact: true) { model.stopPlayback() }.frame(width: 270)
                        if let item = model.sourceItem {
                            CinemaAction(title: "Choose another source", icon: "arrow.triangle.2.circlepath", compact: true) { model.openSources(item) }.frame(width: 290)
                        }
                    }.padding(40).frame(width: 600).background(FrostedSurface())
                }
            }.frame(width: geo.size.width, height: geo.size.height)
                .onContinuousHover { phase in if case .active = phase { showControls() } }
                .onTapGesture { showControls() }
        }
        .onAppear(perform: showControls)
        .onDisappear { hideTask?.cancel() }
        .onChange(of: player.paused) { _, _ in showControls() }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: controls)
    }
    private var playerControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 22) {
                IconAction(title: "Back to browsing", icon: "arrow.left") { model.stopPlayback() }
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.playerItem?.title ?? "").font(.system(size: 28, weight: .medium))
                    Text(player.paused ? "Paused · Take your time." : model.activeSourceLabel.isEmpty ? "Now playing" : model.activeSourceLabel).font(.system(size: 18)).foregroundStyle(Cinema.muted)
                }
                Spacer()
                IconAction(title: "Full screen", icon: "arrow.up.left.and.arrow.down.right") { NSApp.keyWindow?.toggleFullScreen(nil) }
            }.padding(.horizontal, 70).padding(.top, 60).padding(.bottom, 80)
                .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
            VStack(spacing: 20) {
                HStack(spacing: 22) {
                    Text(PlayerController.time(player.position)).monospacedDigit().frame(width: 115, alignment: .leading)
                    Slider(value: Binding(get: { min(player.position, max(1, player.duration)) }, set: { player.seek($0); showControls() }), in: 0...max(1, player.duration))
                        .tint(Cinema.amber).accessibilityLabel("Playback position")
                    Text(PlayerController.time(player.duration)).monospacedDigit().frame(width: 115, alignment: .trailing)
                }.font(.system(size: 22))
                HStack(spacing: 25) {
                    IconAction(title: player.paused ? "Play" : "Pause", icon: player.paused ? "play.fill" : "pause.fill") { player.togglePause() }
                    IconAction(title: "Back 10 seconds", icon: "gobackward.10") { player.seekRelative(-10); showControls() }
                    IconAction(title: "Forward 10 seconds", icon: "goforward.10") { player.seekRelative(10); showControls() }
                    Image(systemName: "speaker.wave.2").font(.system(size: 25))
                    Slider(value: Binding(get: { player.volume }, set: { player.setVolume($0) }), in: 0...100).frame(width: 180).tint(Cinema.text).accessibilityLabel("Volume")
                    Spacer()
                    Text("Space  Pause   ·   ← →  Seek").font(.system(size: 18)).foregroundStyle(Cinema.muted)
                    Spacer()
                    Menu {
                        ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                            Button("\(value.formatted())×") { player.setSpeed(value) }
                        }
                    } label: { Text("\(player.speed.formatted())×").font(.system(size: 24)).frame(width: 75) }.menuStyle(.borderlessButton)
                    CinemaAction(title: "Audio & subtitles", icon: "captions.bubble", compact: true) { model.panel = .subtitles; showControls() }.frame(width: 300)
                }
            }.padding(.horizontal, 80).padding(.bottom, 65).padding(.top, 100)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func showControls() {
        controls = true; hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !player.paused, model.panel == nil else { return }
            controls = false
        }
    }
}

struct SubtitlePanel: View {
    @ObservedObject var player: PlayerController
    @EnvironmentObject private var model: AppModel
    @State private var language = "en"
    @State private var results: [SubtitleResult] = []
    @State private var loading = false
    @State private var message: String?
    @State private var sdhOnly = false
    var body: some View {
        PanelShell(title: "Hear every word.", subtitle: "Audio & subtitles", width: 760) {
            FocusScroll {
                VStack(alignment: .leading, spacing: 26) {
                    Text("Audio").font(.system(size: 28, weight: .medium))
                    if player.audioTracks.isEmpty { Text("Default audio track").font(.system(size: 22)).foregroundStyle(Cinema.muted) }
                    ForEach(player.audioTracks, id: \.id) { track in
                        Button { player.chooseAudio(track.id) } label: {
                            HStack { Text(track.title); Spacer(); if player.selectedAudioID == track.id { Image(systemName: "checkmark").foregroundStyle(Cinema.focus) } }
                                .font(.system(size: 22)).padding(18).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                    Divider()
                    Text("Subtitles").font(.system(size: 28, weight: .medium))
                    Text(player.subtitleName).font(.system(size: 21)).foregroundStyle(Cinema.muted).lineLimit(2)
                    HStack(spacing: 18) {
                        CinemaAction(title: "Off", icon: "nosign", compact: true) { player.subtitlesOff() }
                        CinemaAction(title: "Open file", icon: "folder", compact: true, action: openFile)
                    }
                    HStack {
                        Text("Timing").font(.system(size: 22))
                        Spacer()
                        Button { player.setOffset(player.subtitleOffset - 0.1) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain)
                        Text(String(format: "%+.1f s", player.subtitleOffset)).monospacedDigit().frame(width: 110)
                        Button { player.setOffset(player.subtitleOffset + 0.1) } label: { Image(systemName: "plus.circle") }.buttonStyle(.plain)
                    }.font(.system(size: 24))
                    Text("Positive timing shows subtitles later.").font(.system(size: 18)).foregroundStyle(Cinema.muted)
                    Divider()
                    Text("Find on OpenSubtitles").font(.system(size: 28, weight: .medium))
                    Picker("Language", selection: $language) {
                        Text("English").tag("en"); Text("French").tag("fr"); Text("Spanish").tag("es")
                        Text("German").tag("de"); Text("Portuguese").tag("pt"); Text("Arabic").tag("ar"); Text("Hindi").tag("hi")
                    }.font(.system(size: 23))
                    Toggle("Hearing impaired (SDH) only", isOn: $sdhOnly).font(.system(size: 21)).toggleStyle(.switch)
                    CinemaAction(title: loading ? "Searching…" : "Search subtitles", icon: "magnifyingglass", compact: true, action: search).disabled(loading)
                    if loading { ProgressView() }
                    if let message { Text(message).font(.system(size: 20)).foregroundStyle(Cinema.amber) }
                    ForEach(results.filter { !sdhOnly || $0.hearingImpaired }) { result in
                        Button {
                            loading = true; message = nil
                            Task {
                                defer { loading = false }
                                do { try player.loadSubtitles(try await model.subtitles.download(result)) }
                                catch { message = error.localizedDescription }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(result.release).font(.system(size: 21, weight: .medium)).multilineTextAlignment(.leading)
                                Text("\(result.language.uppercased())\(result.hearingImpaired ? " · SDH" : "") · \(result.downloads.formatted()) downloads").font(.system(size: 17)).foregroundStyle(Cinema.muted)
                            }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    private func openFile() {
        let panel = NSOpenPanel(); panel.title = "Open subtitles"; panel.canChooseDirectories = false
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt"].compactMap { UTType(filenameExtension: $0) }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do { try player.loadSubtitles(url) } catch { message = error.localizedDescription }
        }
    }
    private func search() {
        guard let item = model.playerItem else { return }
        loading = true; message = nil
        Task {
            defer { loading = false }
            do {
                results = try await model.subtitles.search(title: item.title, imdbID: item.imdbID, language: language)
                if results.isEmpty { message = "No subtitles matched this title and language." }
            } catch { message = error.localizedDescription }
        }
    }
}
