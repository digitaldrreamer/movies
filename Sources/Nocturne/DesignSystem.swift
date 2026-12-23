import SwiftUI
import AppKit
import NocturneCore

private struct CinemaMotionKey: EnvironmentKey { static let defaultValue = false }
private struct CinemaCanvasKey: EnvironmentKey { static let defaultValue = CGSize(width: 1920, height: 1080) }
private struct CinemaProofKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var cinemaRenderingProof: Bool {
        get { self[CinemaProofKey.self] }
        set { self[CinemaProofKey.self] = newValue }
    }
    var cinemaCanvasSize: CGSize {
        get { self[CinemaCanvasKey.self] }
        set { self[CinemaCanvasKey.self] = newValue }
    }
    var cinemaReduceMotion: Bool {
        get { self[CinemaMotionKey.self] }
        set { self[CinemaMotionKey.self] = newValue }
    }
}

enum Cinema {
    static let ink = Color(red: 8/255, green: 11/255, blue: 16/255)
    static let text = Color(red: 245/255, green: 243/255, blue: 237/255)
    static let muted = Color(red: 165/255, green: 175/255, blue: 190/255)
    static let amber = Color(red: 232/255, green: 189/255, blue: 112/255)
    static let focus = Color(red: 156/255, green: 206/255, blue: 255/255)
    static let success = Color(red: 167/255, green: 217/255, blue: 187/255)
}

@MainActor
enum ArtworkStore {
    private static var images: [String: NSImage] = [:]
    static func bundled(_ name: String, extension ext: String) -> NSImage? {
        let key = "\(name).\(ext)"
        if let image = images[key] { return image }
        guard let url = AppResources.bundle.url(forResource: name, withExtension: ext, subdirectory: "Resources"),
              let image = NSImage(contentsOf: url) else { return nil }
        images[key] = image; return image
    }
    static func poster(_ index: Int) -> NSImage? {
        crop(key: "poster.\(index)", source: "reference-catalog",
             rect: CGRect(x: [180,490,800,1110,1420][max(0,min(4,index))], y: 152, width: 276, height: 414))
    }
    static func avatar(_ index: Int) -> NSImage? {
        crop(key: "avatar.\(index)", source: "reference-profiles",
             rect: CGRect(x: [270,593,915][max(0,min(2,index))], y: 450, width: 190, height: 190))
    }
    private static func crop(key: String, source: String, rect: CGRect) -> NSImage? {
        if let image = images[key] { return image }
        guard let image = bundled(source, extension: "webp"),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = cg.cropping(to: rect) else { return nil }
        let output = NSImage(cgImage: cropped, size: rect.size)
        images[key] = output; return output
    }
}

struct Artwork: View {
    var item: MediaItem
    var backdrop = false
    @State private var loadedImage: NSImage?
    private var url: URL? {
        (backdrop ? item.backdropURL ?? item.posterURL : item.posterURL).flatMap(URL.init(string:))
    }
    var body: some View {
        GeometryReader { geo in
            Group {
                if let image = loadedImage ?? url.flatMap(ArtworkCache.cached) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else { fallback }
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .task(id: url) {
            loadedImage = nil
            guard let url, ArtworkCache.cached(url) == nil, let data = await ArtworkCache.fetch(url) else { return }
            guard !Task.isCancelled else { return }
            loadedImage = NSImage(data: data)
        }
        .accessibilityHidden(true)
    }
    @ViewBuilder private var fallback: some View {
        if backdrop, (item.artwork == 1 || item.id == "empty"), let image = ArtworkStore.bundled("ibHBZ", extension: "png") {
            Image(nsImage: image).resizable().scaledToFill()
        } else if item.isPreview, let image = ArtworkStore.poster(item.artwork) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            Rectangle().fill(Cinema.ink.gradient).overlay(Image(systemName: "film").font(.system(size: 64)).foregroundStyle(Cinema.muted))
        }
    }
}

struct Avatar: View {
    var index: Int
    var size: CGFloat
    var body: some View {
        Group {
            if let image = ArtworkStore.avatar(index) { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "person.fill").resizable().padding(size * 0.25).background(Cinema.focus) }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
}

struct Backdrop: View {
    var item: MediaItem
    var blurred = false
    @Environment(\.cinemaReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Artwork(item: item, backdrop: true).id(item.id)
                .transition(.opacity).blur(radius: blurred ? 22 : 0)
            LinearGradient(stops: [.init(color: Cinema.ink.opacity(0.91), location: 0),
                                   .init(color: Cinema.ink.opacity(0.63), location: 0.4),
                                   .init(color: Cinema.ink.opacity(0.05), location: 1)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: Cinema.ink.opacity(0.1), location: 0),
                                   .init(color: Cinema.ink.opacity(0.12), location: 0.46),
                                   .init(color: Cinema.ink, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: item.id)
        .allowsHitTesting(false)
    }
}

struct FrostedSurface: View {
    var radius: CGFloat = 26
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(reduceTransparency ? AnyShapeStyle(Cinema.ink) : AnyShapeStyle(.ultraThinMaterial))
            .overlay(RoundedRectangle(cornerRadius: radius).fill(Color(red: 0.055, green: 0.08, blue: 0.12).opacity(0.73)))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.13), lineWidth: 1))
    }
}

struct CinemaButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    @Environment(\.isFocused) private var focused
    @Environment(\.cinemaReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 19 : 23, weight: .semibold))
            .padding(.horizontal, compact ? 22 : 28).frame(minHeight: compact ? 54 : 68)
            .foregroundStyle(primary ? Cinema.ink : Cinema.text)
            .background(primary ? Cinema.text : .white.opacity(configuration.isPressed ? 0.2 : 0.09), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused ? Cinema.focus : .white.opacity(primary ? 0 : 0.12), lineWidth: focused ? 3 : 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CinemaAction: View {
    var title: String
    var icon: String? = nil
    var primary = false
    var compact = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { Image(systemName: icon).frame(width: 24) }
                Text(title).lineLimit(1)
            }.frame(maxWidth: .infinity)
        }
        .buttonStyle(CinemaButtonStyle(primary: primary, compact: compact))
        .cinemaFocusable(priority: primary ? 10 : 1, action: action)
        .focusEffectDisabled()
        .brightness(hover ? 0.06 : 0)
        .onHover { hover = $0 }
    }
}

struct IconAction: View {
    var title: String
    var icon: String
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 26, weight: .regular))
                .foregroundStyle(active ? Cinema.amber : Cinema.text).frame(width: 60, height: 60)
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain).cinemaFocusable(action: action).help(title).accessibilityLabel(title)
    }
}

struct Eyebrow: View {
    var text: String
    var body: some View { Text(text.uppercased()).font(.system(size: 17, weight: .medium)).tracking(1.5).foregroundStyle(Cinema.amber) }
}

struct DisplayTitle: View {
    var text: String
    var size: CGFloat = 72
    var body: some View { Text(text).font(.system(size: size, weight: .medium)).tracking(-size * 0.025).foregroundStyle(Cinema.text).fixedSize(horizontal: false, vertical: true) }
}

struct MoviePoster: View {
    var item: MediaItem
    var width: CGFloat = 276
    var height: CGFloat = 414
    var selected = false
    var progress: Double = 0
    var action: () -> Void
    @State private var hover = false
    @Environment(\.isFocused) private var focused
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottom) {
                Artwork(item: item)
                if progress > 0 {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(Cinema.amber).frame(width: max(0, (width - 28) * min(1, progress)))
                    }.frame(height: 4).padding(14)
                }
            }
            .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused || selected ? Cinema.focus : .white.opacity(hover ? 0.6 : 0.12), lineWidth: focused || selected ? 3 : 1))
            .scaleEffect(hover ? 1.018 : 1)
        }
        .buttonStyle(.plain).cinemaFocusable(priority: 5, action: action).focusEffectDisabled().onHover { hover = $0 }
        .animation(.easeOut(duration: 0.16), value: hover)
        .accessibilityLabel("\(item.title), \(item.year), \(item.kind.rawValue)")
    }
}

struct NativeTextField: View {
    var prompt: String
    @Binding var text: String
    var secure = false
    @FocusState private var editing: Bool
    var body: some View {
        Group {
            if secure { SecureField(prompt, text: $text).focused($editing) }
            else { TextField(prompt, text: $text).focused($editing) }
        }
        .textFieldStyle(.plain).font(.system(size: 24)).foregroundStyle(Cinema.text)
        .padding(.horizontal, 22).frame(height: 70)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .cinemaFocusable { editing = true }
    }
}

struct CinemaStepper: View {
    var title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step = 1
    var body: some View {
        HStack {
            Text(title).font(.system(size: 23))
            Spacer()
            IconAction(title: "Decrease \(title)", icon: "minus.circle") { value = max(range.lowerBound, value - step) }
                .disabled(value <= range.lowerBound)
            Text(String(value)).font(.system(size: 24, weight: .medium)).monospacedDigit().frame(minWidth: 55)
            IconAction(title: "Increase \(title)", icon: "plus.circle") { value = min(range.upperBound, value + step) }
                .disabled(value >= range.upperBound)
        }
    }
}
