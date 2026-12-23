import SwiftUI
import WebKit
import AppKit
import NocturneCore

struct YouTubeSession: Identifiable {
    var id = UUID()
    var videoID: String
    var title: String
    var movie: MediaItem?
}

struct FullScreenYouTubeScreen: View {
    var session: YouTubeSession
    @EnvironmentObject private var model: AppModel
    @State private var failure: String?
    @State private var playbackID = UUID()
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if model.youtubeEnded {
                    Backdrop(item: session.movie ?? model.hero, blurred: true)
                    VStack(spacing: 26) {
                        Eyebrow(text: session.movie == nil ? "Stay curious" : "Something for tonight?")
                        DisplayTitle(text: session.movie?.title ?? session.title, size: 52).multilineTextAlignment(.center)
                        HStack(spacing: 18) {
                            CinemaAction(title: "Replay", icon: "arrow.counterclockwise", compact: true) {
                                model.youtubeEnded = false; playbackID = UUID(); failure = nil
                            }.frame(width: 190)
                            CinemaAction(title: "Go back", icon: "arrow.left", compact: true) { model.youtubeSession = nil }.frame(width: 190)
                            if let movie = session.movie {
                                CinemaAction(title: "Watch movie", icon: "play", primary: true, compact: true) { model.watchAfterTrailer(movie) }.frame(width: 240)
                            }
                        }
                    }.padding(50).background(FrostedSurface()).environment(\.cinemaFocusScope, "youtube")
                } else {
                    VStack(spacing: 0) {
                        HStack {
                            IconAction(title: "Back to title", icon: "arrow.left") { model.youtubeSession = nil }
                            Text(session.title).font(.system(size: 20, weight: .medium)).lineLimit(1)
                            Spacer()
                            Button("Open in YouTube") { openYouTube() }.buttonStyle(.plain).foregroundStyle(Cinema.muted)
                            IconAction(title: "Full screen", icon: "arrow.up.left.and.arrow.down.right") { NSApp.keyWindow?.toggleFullScreen(nil) }
                        }.padding(.horizontal, 24).frame(height: 66)
                        YouTubeSurface(videoID: session.videoID, failure: $failure, ended: $model.youtubeEnded).id(playbackID)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if let failure {
                            HStack { Text(failure); Spacer(); Button("Open in YouTube", action: openYouTube) }
                                .font(.system(size: 18)).padding(18).background(Cinema.ink)
                        }
                    }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height)
        }
        .environment(\.cinemaFocusScope, "youtube")
    }
    private func openYouTube() {
        if let url = URL(string: "https://www.youtube.com/watch?v=\(session.videoID)") { NSWorkspace.shared.open(url) }
    }
}

struct YouTubeSurface: NSViewRepresentable {
    var videoID: String
    @Binding var failure: String?
    @Binding var ended: Bool
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var failure: Binding<String?>
        var ended: Binding<Bool>
        init(failure: Binding<String?>, ended: Binding<Bool>) { self.failure = failure; self.ended = ended }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.name == "nocturnePlayer", let body = message.body as? [String: Any] else { return }
            if body["state"] as? Int == 0 { ended.wrappedValue = true }
            if let error = body["error"] as? Int { failure.wrappedValue = "YouTube couldn't play this video (code \(error)). Open it in YouTube to continue." }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failure.wrappedValue = "This video couldn't load. Try opening it in YouTube."
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, ["https","http"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
            return nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(failure: $failure, ended: $ended) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "nocturnePlayer")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator; view.uiDelegate = context.coordinator
        guard videoID.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil else {
            DispatchQueue.main.async { failure = "The catalog did not provide a valid YouTube video." }; return view
        }
        let origin = "https://\((Bundle.main.bundleIdentifier ?? "dev.nocturne.mac").lowercased())"
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,#player{margin:0;width:100%;height:100%;overflow:hidden;background:#000}</style></head>
        <body><iframe id="player" src="https://www.youtube-nocookie.com/embed/\(videoID)?enablejsapi=1&autoplay=1&playsinline=1&rel=0&origin=\(origin)" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen frameborder="0"></iframe>
        <script src="https://www.youtube.com/iframe_api"></script><script>
        function onYouTubeIframeAPIReady(){new YT.Player('player',{events:{
        onStateChange:function(e){window.webkit.messageHandlers.nocturnePlayer.postMessage({state:e.data})},
        onError:function(e){window.webkit.messageHandlers.nocturnePlayer.postMessage({error:e.data})}
        }});}
        </script></body></html>
        """
        view.loadHTMLString(html, baseURL: URL(string: origin))
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "nocturnePlayer")
        view.stopLoading(); view.loadHTMLString("", baseURL: nil)
    }
}
