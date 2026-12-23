import SwiftUI
import AppKit
import NocturneCore

@MainActor
enum LayoutProof {
    /// Offscreen SwiftUI render checks, separate from interactive app validation.
    static func render(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = AppModel(), navigation = FocusNavigation()
        model.welcomed = true; model.deviceUnlock = false; model.profile = model.profiles.first
        model.refreshLocalState()
        print("Layout render uses \(model.catalog.count) cached titles, first: \(model.hero.title).")
        for (name, width, height) in [
            ("home-1280x800",1280,800), ("home-1920x1080",1920,1080),
            ("home-ultrawide-3008x1080",3008,1080), ("home-ultrawide-3440x1440",3440,1440),
            ("home-ultrawide-5120x1440",5120,1440)
        ] {
            try image(model: model, navigation: navigation, width: width, height: height, to: directory.appendingPathComponent(name + ".png"))
        }
        model.tab = .discover
        try image(model: model, navigation: navigation, width: 3440, height: 1440, to: directory.appendingPathComponent("discover-ultrawide.png"))
        model.panel = .settings
        try image(model: model, navigation: navigation, width: 3440, height: 1440, to: directory.appendingPathComponent("settings-ultrawide.png"))
        model.panel = nil; model.catalog = []; model.localVideos = []; model.providerMessage = "Offline"
        model.tab = .cinema
        try image(model: model, navigation: navigation, width: 1920, height: 1080, to: directory.appendingPathComponent("offline-empty.png"))
        if let movie = model.allMedia.first(where: { $0.trailerID != nil }), let videoID = movie.trailerID {
            model.youtubeSession = YouTubeSession(videoID: videoID, title: "\(movie.title) · Trailer", movie: movie)
            model.youtubeEnded = true
            try image(model: model, navigation: navigation, width: 3440, height: 1440, to: directory.appendingPathComponent("trailer-ended-ultrawide.png"))
        }
        print("Rendered 8 offscreen SwiftUI layout artifacts.")
    }
    private static func image(model: AppModel, navigation: FocusNavigation, width: Int, height: Int, to url: URL) throws {
        let view = CinemaRoot().environmentObject(model).environmentObject(navigation).preferredColorScheme(.dark)
            .environment(\.cinemaRenderingProof, true)
            .frame(width: CGFloat(width), height: CGFloat(height))
        let renderer = ImageRenderer(content: view); renderer.scale = 1
        guard let image = renderer.nsImage, let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}
