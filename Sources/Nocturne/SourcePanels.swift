import SwiftUI
import AppKit
import NocturneCore

struct SourcePanel: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected: String?
    @State private var link = ""
    @State private var error: String?
    private var item: MediaItem { model.sourceItem ?? model.hero }
    var body: some View {
        PanelShell(title: "Choose your source.", subtitle: item.title, width: 860) {
            if item.kind == .series {
                HStack(spacing: 25) {
                    CinemaStepper(title: "Season", value: $model.selectedSeason, range: 1...100)
                    CinemaStepper(title: "Episode", value: $model.selectedEpisode, range: 1...1000)
                    IconAction(title: "Find episode sources", icon: "arrow.clockwise") { model.openSources(item) }
                }.font(.system(size: 21))
            }
            HStack {
                Label("Free peer-to-peer sources", systemImage: "arrow.down.left.circle")
                Spacer()
                Text("\(model.sources.count) unique").foregroundStyle(Cinema.muted)
            }.font(.system(size: 20))
            if let date = model.sourcesSavedAt {
                Text("Saved \(date.formatted(date: .abbreviated, time: .shortened)) · Peer availability can change.")
                    .font(.system(size: 17)).foregroundStyle(Cinema.muted)
            }
            HStack(spacing: 20) {
                HStack(spacing: 8) {
                    ForEach(ViewingQuality.allCases, id: \.self) { quality in
                        Button(quality.rawValue) { model.chooseQuality(quality) }
                            .buttonStyle(CinemaButtonStyle(primary: model.viewingQuality == quality, compact: true))
                            .cinemaFocusable { model.chooseQuality(quality) }
                    }
                }
                CinemaAction(title: "Play best source", icon: "play", primary: true, compact: true) { model.playBestSource() }
                    .disabled(model.sources.isEmpty).frame(width: 260)
            }
            if model.sourceLoading {
                HStack(spacing: 18) { ProgressView(); Text("Combining sources…").font(.system(size: 23)).foregroundStyle(Cinema.muted) }.padding(.vertical, 25)
            }
            FocusScroll {
                VStack(spacing: 16) {
                    ForEach(model.sources) { source in sourceRow(source) }
                    if !model.sourceLoading && model.sources.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("No free source returned.").font(.system(size: 27, weight: .medium))
                            Text(item.imdbID == nil ? "This local title has no catalog identifier. Open its video or paste a source below." : "Try again, add another free provider in Settings, or open a source you already have.")
                                .font(.system(size: 21)).foregroundStyle(Cinema.muted)
                            CinemaAction(title: "Try again", icon: "arrow.clockwise", compact: true) { model.openSources(item) }.frame(width: 200)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(25).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
                    }
                    ForEach(model.sourceFailures.keys.sorted(), id: \.self) { name in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "exclamationmark.circle")
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(name) unavailable").fontWeight(.medium)
                                Text(model.sourceFailures[name] ?? "").foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                        }.font(.system(size: 18)).foregroundStyle(Cinema.amber).padding(.vertical, 8)
                    }
                }
            }.frame(maxHeight: .infinity)
            if let source = model.sources.first(where: { $0.id == selected }) {
                CinemaAction(title: "Play this source manually", icon: "play", compact: true) { model.playSource(source) }
            }
            Divider().overlay(.white.opacity(0.1))
            HStack(spacing: 16) {
                NativeTextField(prompt: "Video URL or magnet link", text: $link).onSubmit(playLink)
                IconAction(title: "Open pasted source", icon: "arrow.right.circle", action: playLink)
            }
            if let error { Text(error).foregroundStyle(Cinema.amber).font(.system(size: 18)) }
            CinemaAction(title: "Open video or torrent file", icon: "folder", compact: true) { model.openLocalFile() }
            Text("Matching torrents are merged across providers. Availability depends on peers; no health score is assumed.")
                .font(.system(size: 17)).foregroundStyle(Cinema.muted)
        }
        .onChange(of: model.sources) { _, value in if selected == nil || !value.contains(where: { $0.id == selected }) { selected = value.first?.id } }
    }
    private func sourceRow(_ source: SourceOption) -> some View {
        Button { selected = source.id } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(source.title.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 24, weight: .semibold))
                    Spacer()
                    if let size = source.size { Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).font(.system(size: 21)).foregroundStyle(Cinema.muted) }
                    Image(systemName: selected == source.id ? "checkmark.circle.fill" : "circle").foregroundStyle(selected == source.id ? Cinema.focus : Cinema.muted)
                }
                Text(source.detail).font(.system(size: 18)).foregroundStyle(Cinema.muted).lineLimit(3).multilineTextAlignment(.leading)
                HStack {
                    Text(source.providers.joined(separator: " + ")).font(.system(size: 17, weight: .medium))
                    Spacer()
                    Text("P2P · Direct to Mac").font(.system(size: 17)).foregroundStyle(Cinema.muted)
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(selected == source.id ? 0.11 : 0.035), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(selected == source.id ? Cinema.focus : .white.opacity(0.12), lineWidth: selected == source.id ? 2 : 1))
        }.buttonStyle(.plain).cinemaFocusable(priority: 5) { selected = source.id }
    }
    private func playLink() {
        do { model.start(try PlaybackSource.parse(link), item: item) }
        catch { self.error = error.localizedDescription }
    }
}

struct ReviewsPanel: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PanelShell(title: "Other points of view.", subtitle: "Community reviews · TMDB", width: 860) {
            if model.reviewLoading { ProgressView().controlSize(.large) }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(model.reviews) { review in
                        VStack(alignment: .leading, spacing: 18) {
                            HStack {
                                Text(review.author).font(.system(size: 25, weight: .semibold))
                                Spacer()
                                if let rating = review.rating { Label(String(format: "%.1f", rating), systemImage: "star.fill").foregroundStyle(Cinema.amber) }
                            }
                            Text(review.content).font(.system(size: 21)).lineSpacing(8).textSelection(.enabled)
                            if let url = review.url { Link("Read on TMDB", destination: url).font(.system(size: 18)).foregroundStyle(Cinema.focus) }
                        }.padding(28).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
                    }
                    if model.reviews.isEmpty && !model.reviewLoading {
                        DisplayTitle(text: "No reviews to show yet.", size: 34)
                        Text(model.vault.read("tmdb")?.isEmpty != false ? "Add a free TMDB API token in Connections to load community reviews." : "Reviews may be unavailable for this title or while offline.")
                            .font(.system(size: 23)).foregroundStyle(Cinema.muted)
                        CinemaAction(title: "Connections", icon: "slider.horizontal.3", compact: true) { model.panel = .settings }.frame(width: 240)
                    }
                    if let message = model.providerMessage { Text(message).font(.system(size: 19)).foregroundStyle(Cinema.muted) }
                }
            }
            Text("Reviews belong to their authors. Ratings retain their source attribution.").font(.system(size: 17)).foregroundStyle(Cinema.muted)
        }
    }
}
