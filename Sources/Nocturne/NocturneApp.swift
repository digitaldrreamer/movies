import SwiftUI
import AppKit
import NocturneCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct NocturneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var navigation = FocusNavigation()
    init() {
        if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--render-layouts=") }) {
            do { try LayoutProof.render(to: URL(fileURLWithPath: String(argument.dropFirst(17)))); exit(0) }
            catch { print("Offscreen render failed: \(error)"); exit(1) }
        }
    }
    var body: some Scene {
        WindowGroup {
            CinemaRoot().environmentObject(model).environmentObject(navigation)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1120, minHeight: 700)
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1440, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open video or torrent…") { model.openLocalFile() }.keyboardShortcut("o")
            }
            CommandMenu("Cinema") {
                Button("Search") { model.detail = nil; model.tab = .discover }.keyboardShortcut("f")
                Button("Switch profile") { model.switchProfile() }.keyboardShortcut("p", modifiers: [.command,.shift])
                Button("Settings…") { model.panel = .settings }.keyboardShortcut(",")
                Button("Toggle full screen") { NSApp.keyWindow?.toggleFullScreen(nil) }.keyboardShortcut("f", modifiers: [.command,.control])
            }
        }
    }
}

struct CinemaRoot: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @EnvironmentObject private var navigation: FocusNavigation
    var body: some View {
        GeometryReader { geo in
            let layout = WindowLayout(width: geo.size.width, height: geo.size.height)
            let scale = layout.scale
            let canvasSize = CGSize(width: layout.canvasWidth, height: layout.canvasHeight)
            ZStack {
                Cinema.ink
                if let youtube = model.youtubeSession {
                    FullScreenYouTubeScreen(session: youtube)
                } else if model.playerItem != nil {
                    PlayerScreen(player: model.player).environmentObject(model)
                } else {
                    Backdrop(item: model.detail ?? model.hero, blurred: model.profile == nil || model.panel != nil)
                    canvas.frame(width: canvasSize.width, height: canvasSize.height)
                        .environment(\.cinemaCanvasSize, canvasSize)
                        .environment(\.cinemaFocusScope, "root")
                        .scaleEffect(scale, anchor: .center).frame(width: geo.size.width, height: geo.size.height)
                }
                if model.panel != nil && (!model.deviceUnlock || model.deviceAuthorized) {
                    panelCanvas.frame(width: canvasSize.width, height: canvasSize.height)
                        .environment(\.cinemaCanvasSize, canvasSize)
                        .environment(\.cinemaFocusScope, model.panel?.id ?? "root")
                        .scaleEffect(scale, anchor: .center).frame(width: geo.size.width, height: geo.size.height)
                }
                if model.preparing {
                    preparingCanvas.frame(width: canvasSize.width, height: canvasSize.height)
                        .environment(\.cinemaFocusScope, "preparing")
                        .scaleEffect(scale, anchor: .center).frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .foregroundStyle(Cinema.text)
        .environment(\.cinemaReduceMotion, systemReduceMotion || model.reduceMotion)
        .background(KeyMonitor { event in
            if NSApp.keyWindow?.attachedSheet != nil || RunLoop.current.currentMode == .eventTracking { return false }
            if event.keyCode == 53 { model.escape(); return true }
            guard !(NSApp.keyWindow?.firstResponder is NSTextView),
                  !event.modifierFlags.contains(.command), !event.modifierFlags.contains(.control) else { return false }
            if model.youtubeSession != nil && !model.youtubeEnded { return false }
            if model.playerItem != nil && model.panel == nil && !model.preparing {
                switch event.keyCode {
                case 49: model.player.togglePause(); return true
                case 123: model.player.seekRelative(-10); return true
                case 124: model.player.seekRelative(10); return true
                case 125: model.player.setVolume(model.player.volume - 5); return true
                case 126: model.player.setVolume(model.player.volume + 5); return true
                default: break
                }
                if event.charactersIgnoringModifiers == "s" { model.panel = .subtitles; return true }
            }
            let scope = model.preparing ? "preparing" : model.youtubeSession != nil ? "youtube" : model.panel?.id ?? "root"
            switch event.keyCode {
            case 123: return navigation.move(x: -1, y: 0, scope: scope)
            case 124: return navigation.move(x: 1, y: 0, scope: scope)
            case 125: return navigation.move(x: 0, y: 1, scope: scope)
            case 126: return navigation.move(x: 0, y: -1, scope: scope)
            case 36, 76: return navigation.activate(scope: scope)
            default: break
            }
            if event.charactersIgnoringModifiers == "f" { NSApp.keyWindow?.toggleFullScreen(nil); return true }
            return false
        })
        .alert("Nocturne", isPresented: Binding(get: { model.notice != nil || model.startupError != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.startupError ?? model.notice ?? "") }
        .onDisappear { model.stopPlayback() }
    }
    @ViewBuilder private var canvas: some View {
        ZStack {
            if model.deviceUnlock && !model.deviceAuthorized { DeviceLockScreen() }
            else if !model.welcomed { WelcomeScreen() }
            else if model.profile == nil { ProfilesScreen() }
            else { BrowseScreen() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var panelCanvas: some View {
        ZStack {
            Color.black.opacity(0.38).onTapGesture { model.panel = nil }
            if let panel = model.panel {
                switch panel {
                case .sources: SourcePanel()
                case .settings: SettingsPanel()
                case .reviews: ReviewsPanel()
                case .editProfile(let profile): ProfileEditor(profile: profile)
                case .unlock(let profile): UnlockPanel(profile: profile)
                case .subtitles: SubtitlePanel(player: model.player)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var preparingCanvas: some View {
        ZStack {
            Color.black.opacity(0.65)
            VStack(spacing: 28) {
                ProgressView().controlSize(.large).tint(Cinema.amber)
                Eyebrow(text: "On this Mac")
                DisplayTitle(text: "Settling in.", size: 56)
                Text(model.preparationMessage).font(.system(size: 24)).foregroundStyle(Cinema.muted)
                Text("Video travels straight to your device.").font(.system(size: 19)).foregroundStyle(Cinema.muted)
                CinemaAction(title: "Cancel", compact: true) { model.cancelPreparation() }.frame(width: 180)
            }.padding(64).frame(width: 760).background(FrostedSurface())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct KeyMonitor: NSViewRepresentable {
    var action: (NSEvent) -> Bool
    final class Coordinator {
        var monitor: Any?
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in action(event) ? nil : event }
        return NSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct PanelShell<Content: View>: View {
    var title: String
    var subtitle: String = ""
    var width: CGFloat = 720
    @ViewBuilder var content: Content
    @EnvironmentObject private var model: AppModel
    var body: some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        DisplayTitle(text: title, size: 44)
                        if !subtitle.isEmpty { Text(subtitle).font(.system(size: 20)).foregroundStyle(Cinema.muted) }
                    }
                    Spacer()
                    IconAction(title: "Close panel", icon: "xmark") { model.panel = nil }
                }
                content
                Spacer(minLength: 0)
            }
            .padding(42).frame(width: width, height: 920).background(FrostedSurface())
        }.padding(60)
    }
}
