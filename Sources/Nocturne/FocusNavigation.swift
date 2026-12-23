import SwiftUI
import NocturneCore

private struct FocusScopeKey: EnvironmentKey { static let defaultValue = "root" }
extension EnvironmentValues {
    var cinemaFocusScope: String {
        get { self[FocusScopeKey.self] }
        set { self[FocusScopeKey.self] = newValue }
    }
}

@MainActor
final class FocusNavigation: ObservableObject {
    struct Entry { var frame: CGRect; var scope: String; var priority: Int; var activate: () -> Void }
    @Published var current: String?
    private var entries: [String: Entry] = [:]
    func register(_ id: String, frame: CGRect, scope: String, priority: Int, activate: @escaping () -> Void) {
        entries[id] = Entry(frame: frame, scope: scope, priority: priority, activate: activate)
    }
    func remove(_ id: String) { entries.removeValue(forKey: id) }
    private func available(_ scope: String) -> [(key: String, value: Entry)] {
        entries.filter { $0.value.scope == scope && !$0.value.frame.isEmpty }
            .sorted {
                if $0.value.priority != $1.value.priority { return $0.value.priority > $1.value.priority }
                if abs($0.value.frame.minY - $1.value.frame.minY) > 12 { return $0.value.frame.minY < $1.value.frame.minY }
                return $0.value.frame.minX < $1.value.frame.minX
            }
    }
    func activate(scope: String) -> Bool {
        let candidates = available(scope)
        if let current, let item = entries[current], item.scope == scope { item.activate(); return true }
        if let first = candidates.first { current = first.key; first.value.activate(); return true }
        return false
    }
    func move(x: CGFloat, y: CGFloat, scope: String) -> Bool {
        let candidates = available(scope)
        guard !candidates.isEmpty else { return false }
        guard let current, let origin = entries[current], origin.scope == scope else { self.current = candidates[0].key; return true }
        let targets = candidates.map { FocusTarget(id: $0.key, frame: $0.value.frame) }
        if let next = SpatialFocus.next(from: FocusTarget(id: current, frame: origin.frame), targets: targets, x: x, y: y) { self.current = next }
        return true
    }
}

struct CinemaFocusModifier: ViewModifier {
    var priority: Int = 0
    var action: () -> Void
    @EnvironmentObject private var navigation: FocusNavigation
    @Environment(\.cinemaFocusScope) private var scope
    @Environment(\.isEnabled) private var enabled
    @State private var id = UUID().uuidString
    @State private var lastFrame = CGRect.zero
    @FocusState private var nativeFocus: Bool
    func body(content: Content) -> some View {
        content
            .id(id)
            .focusable().focused($nativeFocus).focusEffectDisabled()
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(navigation.current == id ? Cinema.focus : .clear, lineWidth: 3).allowsHitTesting(false))
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { register(geometry.frame(in: .global)) }
                        .onChange(of: geometry.frame(in: .global)) { _, value in register(value) }
                }
            }
            .onDisappear { navigation.remove(id) }
            .onChange(of: enabled) { _, value in if value { register(lastFrame) } else { navigation.remove(id) } }
            .onChange(of: navigation.current) { _, value in nativeFocus = value == id }
            .onChange(of: nativeFocus) { _, value in if value { navigation.current = id } }
    }
    private func register(_ frame: CGRect) {
        lastFrame = frame
        guard enabled else { navigation.remove(id); return }
        navigation.register(id, frame: frame, scope: scope, priority: priority, activate: action)
    }
}

struct FocusScroll<Content: View>: View {
    var axis: Axis.Set = .vertical
    @ViewBuilder var content: Content
    @EnvironmentObject private var navigation: FocusNavigation
    @Environment(\.cinemaRenderingProof) private var renderingProof
    var body: some View {
        if renderingProof {
            // ImageRenderer cannot render AppKit's native scroll surfaces.
            // Lay out the same content at the viewport's initial scroll position.
            GeometryReader { geometry in
                content
                    .frame(width: axis == .vertical ? geometry.size.width : nil, alignment: .topLeading)
                    .fixedSize(horizontal: axis == .horizontal, vertical: axis == .vertical)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                    .clipped()
            }
        } else {
            ScrollViewReader { reader in
                ScrollView(axis, showsIndicators: false) { content }
                    .onChange(of: navigation.current) { _, value in
                        if let value { reader.scrollTo(value, anchor: .center) }
                    }
                }
            }
    }
}

extension View {
    func cinemaFocusable(priority: Int = 0, action: @escaping () -> Void) -> some View {
        modifier(CinemaFocusModifier(priority: priority, action: action))
    }
}
