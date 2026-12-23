import SwiftUI
import AppKit
import NocturneCore

struct DocumentaryScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var filter = "All"
    @Environment(\.cinemaCanvasSize) private var canvas
    private var columns: Int { max(1, Int((canvas.width - 160 + 24) / 444)) }
    private var items: [MediaItem] {
        model.documentaries.filter {
            filter == "All" || (filter == "Documentary films" ? $0.publisher == nil : $0.publisher == filter)
        }
    }
    var body: some View {
        FocusScroll {
            VStack(alignment: .leading, spacing: 30) {
                Eyebrow(text: "The world, a little closer")
                DisplayTitle(text: "Stories worth staying for.", size: 76)
                Text("Established documentary publishers. Films rated 7.5 and above. Room to go deeper.")
                    .font(.system(size: 25)).foregroundStyle(Cinema.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22), count: 4), spacing: 22) {
                    ForEach(DocumentaryPublisher.curated) { publisher in
                        Button {
                            filter = publisher.name
                            if items.isEmpty { NSWorkspace.shared.open(URL(string: publisher.url)!) }
                        } label: {
                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text(publisher.name).font(.system(size: 27, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "arrow.up.right").foregroundStyle(Cinema.focus)
                                }
                                Text(publisher.focus).font(.system(size: 21)).foregroundStyle(Cinema.muted).frame(height: 55, alignment: .top)
                                Text("Explore collection").font(.system(size: 18)).foregroundStyle(Cinema.amber)
                            }.padding(27).frame(maxWidth: .infinity, alignment: .leading).background(FrostedSurface(radius: 20))
                        }.buttonStyle(.plain).cinemaFocusable { choosePublisher(publisher) }
                    }
                }
                HStack(spacing: 15) {
                    ForEach(["All", "Documentary films"] + DocumentaryPublisher.curated.map(\.name), id: \.self) { value in
                        Button { filter = value } label: {
                            Text(value).font(.system(size: 19)).padding(.horizontal, 20).padding(.vertical, 14)
                                .foregroundStyle(filter == value ? Cinema.ink : Cinema.text)
                                .background(filter == value ? Cinema.text : .white.opacity(0.07), in: Capsule())
                        }.buttonStyle(.plain).cinemaFocusable { filter = value }
                    }
                    Spacer()
                    if model.documentaryLoading { ProgressView() }
                }
                if items.isEmpty {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(model.documentaryLoading ? "Finding stories with substance…" : "No saved releases here yet.").font(.system(size: 32))
                        Text("You can explore the publishers' full collections above. Saved titles remain available while offline.")
                            .font(.system(size: 23)).foregroundStyle(Cinema.muted)
                    }.padding(.vertical, 55)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: columns), alignment: .leading, spacing: 36) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 14) {
                            Button { model.showDetails(item) } label: {
                                Artwork(item: item, backdrop: true).frame(height: (canvas.width - 160 - CGFloat(columns - 1) * 24) / CGFloat(columns) * 9 / 16)
                                    .overlay(alignment: .bottomTrailing) { Image(systemName: item.youtubeID == nil ? "film" : "play.circle.fill").font(.system(size: 36)).shadow(radius: 10).padding(18) }
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                            }.buttonStyle(.plain).cinemaFocusable(priority: 5) { model.showDetails(item) }
                            Text(item.title).font(.system(size: 23, weight: .medium)).lineLimit(2).frame(height: 60, alignment: .top)
                            HStack {
                                Text(item.publisher ?? "Documentary film")
                                Spacer()
                                if let rating = item.rating { Label(String(format: "%.1f", rating), systemImage: "star.fill").foregroundStyle(Cinema.amber) }
                            }.font(.system(size: 18)).foregroundStyle(Cinema.muted)
                        }
                    }
                }
                HStack(spacing: 25) {
                    CinemaAction(title: "More documentary films", icon: "plus", compact: true) { model.loadDocumentaries(more: true) }.frame(width: 330).disabled(model.documentaryLoading)
                    CinemaAction(title: "Refresh", icon: "arrow.clockwise", compact: true) { model.loadDocumentaries() }.frame(width: 190).disabled(model.documentaryLoading)
                }
                if !model.documentaryFailures.isEmpty {
                    Text("Some collections are unavailable. Showing the titles saved on this Mac.").font(.system(size: 19)).foregroundStyle(Cinema.muted)
                }
                Text("YouTube publisher releases use the publisher's player. Resolution and regional availability depend on the release.")
                    .font(.system(size: 18)).foregroundStyle(Cinema.muted)
            }.padding(.horizontal, 80).padding(.top, 35).padding(.bottom, 60)
        }.onAppear { if model.documentaries.isEmpty { model.loadDocumentaries() } }
    }
    private func choosePublisher(_ publisher: DocumentaryPublisher) {
        filter = publisher.name
        if items.isEmpty { NSWorkspace.shared.open(URL(string: publisher.url)!) }
    }
}
