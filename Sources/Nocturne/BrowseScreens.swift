import SwiftUI
import AppKit
import NocturneCore

struct BrowseScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            navigation.padding(.horizontal, 80).frame(height: 120)
            if let detail = model.detail { DetailScreen(item: detail) }
            else if !model.hasAvailableContent && model.providerMessage != nil && (model.tab == .cinema || model.tab == .series) { OfflineScreen() }
            else if !model.hasAvailableContent && model.loadingCatalog && (model.tab == .cinema || model.tab == .series) { LoadingCatalogScreen() }
            else {
                switch model.tab {
                case .cinema, .series: HomeScreen()
                case .discover: CollectionScreen(mode: .discover)
                case .library: CollectionScreen(mode: .library)
                case .documentaries: DocumentaryScreen()
                }
            }
        }
    }
    private var navigation: some View {
        HStack(spacing: 34) {
            Button { model.tab = .cinema; model.detail = nil } label: {
                Text("NOCTURNE").font(.system(size: 25, weight: .semibold)).tracking(4)
            }.buttonStyle(.plain).cinemaFocusable { model.tab = .cinema; model.detail = nil }.padding(.trailing, 45)
            ForEach(MainTab.allCases, id: \.self) { tab in
                Button { model.tab = tab; model.detail = nil } label: {
                    VStack(spacing: 14) {
                        Text(tab.rawValue).font(.system(size: 25, weight: model.tab == tab ? .semibold : .regular))
                            .foregroundStyle(model.tab == tab ? Cinema.text : Cinema.muted)
                        Circle().fill(model.tab == tab ? Cinema.focus : .clear).frame(width: 5, height: 5)
                    }.padding(.top, 19)
                }.buttonStyle(.plain).cinemaFocusable { model.tab = tab; model.detail = nil }
            }
            Spacer(minLength: 0)
            HStack(spacing: 20) {
                IconAction(title: "Search", icon: "magnifyingglass") { model.tab = .discover; model.detail = nil }
                IconAction(title: "Open a video or torrent", icon: "folder") { model.openLocalFile() }
                IconAction(title: "Settings", icon: "slider.horizontal.3") { model.panel = .settings }
                Button { model.switchProfile() } label: { Avatar(index: model.profile?.avatar ?? 0, size: 56) }
                    .buttonStyle(.plain).cinemaFocusable { model.switchProfile() }.help("Switch profile")
            }
        }
    }
}

struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel
    private var items: [MediaItem] { model.visibleItems }
    var body: some View {
        FocusScroll {
            VStack(alignment: .leading, spacing: 0) {
                FocusScroll(axis: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(Array(items.prefix(12))) { item in
                            VStack(alignment: .leading, spacing: 14) {
                                MoviePoster(item: item, width: model.hero.id == item.id ? 120 : 104, height: model.hero.id == item.id ? 146 : 126, selected: model.hero.id == item.id) {
                                    model.hero = item
                                }.onHover { if $0 { model.hero = item } }
                                if model.hero.id == item.id { Text(item.title).font(.system(size: 17)).lineLimit(1).frame(width: 150, alignment: .leading) }
                            }.frame(width: 120, alignment: .leading)
                        }
                    }.padding(.top, 30).padding(.bottom, 10)
                }.frame(height: 230)
                feature
                rail.padding(.top, 35)
                HStack(spacing: 30) {
                    Text("↑ ↓ ← →  Browse    ·    Enter  Select    ·    Esc  Back    ·    F  Full screen    ·    ⌘F  Search")
                    Spacer()
                    if model.loadingCatalog { ProgressView().controlSize(.small); Text("Loading catalog") }
                    else { Text(model.providerMessage == nil ? "CINEMETA CATALOG" : "SAVED ON THIS MAC") }
                }.font(.system(size: 17)).foregroundStyle(Cinema.muted.opacity(0.7)).padding(.top, 30)
                if let message = model.providerMessage {
                    HStack {
                        Text(message)
                        Button("Retry") { model.loadCatalog() }.buttonStyle(.plain).foregroundStyle(Cinema.focus)
                    }.font(.system(size: 18)).foregroundStyle(Cinema.muted).padding(.top, 12)
                }
            }.padding(.horizontal, 80).padding(.bottom, 40)
        }
    }
    private var feature: some View {
        VStack(alignment: .leading, spacing: 22) {
            Eyebrow(text: "Tonight's feature")
            DisplayTitle(text: model.hero.title.uppercased(), size: model.hero.title.count > 24 ? 78 : 108)
                .lineLimit(2).frame(maxWidth: 1200, alignment: .leading)
            MediaFacts(item: model.hero)
            Text(model.hero.synopsis).font(.system(size: 27)).lineSpacing(7)
                .foregroundStyle(Cinema.muted).lineLimit(2).frame(width: 760, alignment: .leading).frame(minHeight: 74, alignment: .top)
            HStack(spacing: 20) {
                CinemaAction(title: model.localVideos.contains(where: { $0.item.id == model.hero.id }) ? "Play on this Mac" : "Find sources", icon: "play", primary: true) { model.playAvailable(model.hero) }.frame(width: 265)
                CinemaAction(title: "More details", icon: "info.circle") { model.showDetails(model.hero) }.frame(width: 245)
                IconAction(title: model.saved.contains(model.hero.id) ? "Remove from library" : "Add to library",
                           icon: model.saved.contains(model.hero.id) ? "checkmark" : "plus", active: model.saved.contains(model.hero.id)) {
                    model.toggleSaved(model.hero)
                }.background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }.padding(.top, 10)
        }
    }
    private var rail: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text(model.continueWatching.isEmpty ? "A good place to start" : "Pick up where you left off").font(.system(size: 30, weight: .medium))
                Spacer()
                Text(model.continueWatching.isEmpty ? "EXPLORE THE CATALOG" : "YOUR EVENING, CONTINUED").font(.system(size: 14)).foregroundStyle(Cinema.muted)
            }
            FocusScroll(axis: .horizontal) {
                HStack(spacing: 24) {
                    ForEach(Array((model.continueWatching.isEmpty ? items : model.continueWatching).prefix(12))) { item in
                        landscapeCard(item)
                    }
                }
            }.frame(height: 145)
            if !model.localVideos.isEmpty {
                Text("Available on this Mac").font(.system(size: 30, weight: .medium)).padding(.top, 14)
                FocusScroll(axis: .horizontal) {
                    HStack(spacing: 24) {
                        ForEach(model.localVideos) { video in
                            VStack(alignment: .leading, spacing: 10) {
                                CinemaAction(title: video.item.title, icon: "play.circle", compact: true) { model.playAvailable(video.item) }.frame(width: 420)
                                Text(video.isComplete ? "Available on this Mac" : "Partially buffered · Play saved portion").font(.system(size: 17)).foregroundStyle(Cinema.muted)
                            }
                        }
                    }
                }.frame(height: 100)
            }
        }
    }
    private func landscapeCard(_ item: MediaItem) -> some View {
        Button { model.showDetails(item) } label: {
            ZStack(alignment: .bottomLeading) {
                Artwork(item: item, backdrop: true)
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 9) {
                    Text(item.title).font(.system(size: 23, weight: .semibold))
                    if let p = model.progress.first(where: { $0.mediaID == item.id }) {
                        Text("\(p.remainingMinutes) min left").font(.system(size: 17)).foregroundStyle(Cinema.muted)
                    } else { Text(item.genres.prefix(2).joined(separator: " / ")).font(.system(size: 17)).foregroundStyle(Cinema.muted) }
                }.padding(22)
            }.frame(width: 420, height: 145).clipShape(RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain).cinemaFocusable(priority: 5) { model.showDetails(item) }
    }
}

struct MediaFacts: View {
    var item: MediaItem
    var body: some View {
        HStack(spacing: 23) {
                    if !item.year.isEmpty { Text(item.year) }
            if !item.genres.isEmpty { Text("·"); Text(item.genres.prefix(2).joined(separator: " / ")) }
            Text("·"); Text(item.runtime)
        }.font(.system(size: 23)).foregroundStyle(Cinema.muted)
    }
}

struct CollectionScreen: View {
    var mode: MainTab
    @EnvironmentObject private var model: AppModel
    @State private var genre = "All"
    @Environment(\.cinemaCanvasSize) private var canvas
    private var columnCount: Int { max(1, Int((canvas.width - 160 + 24) / 294)) }
    @FocusState private var searchFocused: Bool
    private var source: [MediaItem] {
        if mode == .library { return CatalogMerge.deduplicate(model.localVideos.map(\.item) + model.libraryItems) }
        return model.searchText.isEmpty ? model.catalog : model.searchResults
    }
    private var items: [MediaItem] { source.filter { genre == "All" || $0.genres.contains(genre) } }
    private var genres: [String] { ["All"] + Array(Set(source.flatMap(\.genres))).sorted().prefix(9) }
    var body: some View {
        FocusScroll {
            VStack(alignment: .leading, spacing: 30) {
                Eyebrow(text: mode == .library ? "A little more you" : "Follow your curiosity")
                DisplayTitle(text: mode == .library ? "Your next good evening." : "What are you in the mood for?", size: 64)
                if mode == .discover {
                    HStack(spacing: 22) {
                        Image(systemName: "magnifyingglass").font(.system(size: 30))
                        TextField("Films, series, a feeling…", text: $model.searchText).textFieldStyle(.plain).font(.system(size: 32))
                            .focused($searchFocused).cinemaFocusable(priority: 10) { searchFocused = true }
                            .onChange(of: model.searchText) { _, _ in model.search() }
                        if model.searching { ProgressView() }
                        if !model.searchText.isEmpty {
                            IconAction(title: "Clear search", icon: "xmark") { model.searchText = ""; model.search() }
                        }
                    }.padding(24).background(FrostedSurface(radius: 18))
                }
                HStack(spacing: 14) {
                    ForEach(genres, id: \.self) { value in
                        Button { genre = value } label: {
                            Text(value).font(.system(size: 20)).padding(.horizontal, 22).padding(.vertical, 14)
                                .foregroundStyle(genre == value ? Cinema.ink : Cinema.text)
                                .background(genre == value ? Cinema.text : .white.opacity(0.07), in: Capsule())
                        }.buttonStyle(.plain).cinemaFocusable { genre = value }
                    }
                }
                if items.isEmpty {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(mode == .library ? "Save something worth looking forward to." : model.searching ? "Looking for your next film…" : "No titles here yet.").font(.system(size: 34))
                        Text(mode == .library ? "Use the + button on any title. Your list stays with this profile." : "Try another title or explore the catalog.").font(.system(size: 24)).foregroundStyle(Cinema.muted)
                    }.padding(.vertical, 70)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 240), spacing: 24), count: columnCount), alignment: .leading, spacing: 35) {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 14) {
                                MoviePoster(item: item, width: (canvas.width - 160 - CGFloat(columnCount - 1) * 24) / CGFloat(columnCount), height: 360) { model.showDetails(item) }
                                Text(item.title).font(.system(size: 23, weight: .medium)).lineLimit(1)
                                Text("\(item.year)  ·  \(item.kind == .series ? "Series" : "Film")").font(.system(size: 18)).foregroundStyle(Cinema.muted)
                            }
                        }
                    }
                }
                if let message = model.providerMessage { Text(message).font(.system(size: 19)).foregroundStyle(Cinema.muted) }
            }.padding(.horizontal, 80).padding(.top, 40).padding(.bottom, 60)
        }
    }
}

struct DetailScreen: View {
    var item: MediaItem
    @EnvironmentObject private var model: AppModel
    @State private var season = 1
    private var seasons: [Int] { Array(Set(model.episodes.map(\.season))).sorted() }
    var body: some View {
        FocusScroll {
            VStack(alignment: .leading, spacing: 28) {
                Button { model.detail = nil } label: { Label("Back to browsing", systemImage: "arrow.left").font(.system(size: 21)) }.buttonStyle(.plain).cinemaFocusable { model.detail = nil }.foregroundStyle(Cinema.muted)
                Spacer().frame(height: 75)
                Eyebrow(text: item.kind == .series ? "Series" : "Feature film")
                DisplayTitle(text: item.title.uppercased(), size: 96).frame(maxWidth: 1280, alignment: .leading)
                MediaFacts(item: item)
                if let rating = item.rating {
                    HStack(spacing: 14) {
                        Image(systemName: "star.fill").foregroundStyle(Cinema.amber)
                        Text(String(format: "%.1f", rating)).fontWeight(.semibold)
                        Text("/ 10").foregroundStyle(Cinema.muted)
                        Text(item.ratingProvider ?? "Provider rating").foregroundStyle(Cinema.muted)
                        if item.ratingCount > 0 { Text("· \(item.ratingCount.formatted()) votes").foregroundStyle(Cinema.muted) }
                    }.font(.system(size: 24))
                }
                Text(item.synopsis.isEmpty ? "More details will appear when the catalog is available." : item.synopsis)
                    .font(.system(size: 28)).lineSpacing(8).foregroundStyle(Cinema.muted).frame(width: 980, alignment: .leading)
                HStack(spacing: 20) {
                    CinemaAction(title: item.youtubeID != nil ? "Watch documentary" : model.localVideos.contains(where: { $0.item.id == item.id }) ? "Play on this Mac" : "Find sources", icon: "play", primary: true) { model.playAvailable(item) }.frame(width: 300)
                    CinemaAction(title: model.saved.contains(item.id) ? "In your library" : "Add to library",
                                 icon: model.saved.contains(item.id) ? "checkmark" : "plus") { model.toggleSaved(item) }.frame(width: 270)
                    CinemaAction(title: "Reviews", icon: "text.bubble") { model.loadReviews() }.frame(width: 210)
                    if item.youtubeID == nil, item.imdbID != nil {
                        CinemaAction(title: "Trailer", icon: "play.rectangle") { model.openTrailer(item) }.frame(width: 200)
                    }
                }.padding(.vertical, 12)
                if let publisher = item.publisher {
                    Text("From \(publisher) · Official publisher release on YouTube").font(.system(size: 21)).foregroundStyle(Cinema.muted)
                }
                if item.kind == .series { episodeList }
                Text("Sources are combined into one list. Playback happens directly on your Mac.")
                    .font(.system(size: 19)).foregroundStyle(Cinema.muted).padding(.top, 20)
            }.padding(.horizontal, 80).padding(.top, 25).padding(.bottom, 60)
        }.onChange(of: item.id) { _, _ in season = 1 }
    }
    private var episodeList: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Episodes").font(.system(size: 32, weight: .medium))
                Spacer()
                if !seasons.isEmpty {
                    Picker("Season", selection: $season) { ForEach(seasons, id: \.self) { Text("Season \($0)").tag($0) } }
                        .font(.system(size: 22)).frame(width: 240)
                }
            }
            if model.episodes.isEmpty { Text("Episode details are unavailable. You can still choose a season and episode in Sources.").foregroundStyle(Cinema.muted).font(.system(size: 21)) }
            ForEach(model.episodes.filter { $0.season == season }) { episode in
                Button { model.openSources(item, episode: episode) } label: {
                    HStack(spacing: 26) {
                        Text(String(format: "%02d", episode.number)).font(.system(size: 30)).foregroundStyle(Cinema.muted).frame(width: 65)
                        VStack(alignment: .leading, spacing: 9) {
                            Text(episode.title).font(.system(size: 25, weight: .medium))
                            if !episode.synopsis.isEmpty { Text(episode.synopsis).font(.system(size: 20)).foregroundStyle(Cinema.muted).lineLimit(2) }
                        }
                        Spacer()
                        Image(systemName: "play.circle").font(.system(size: 34))
                    }.padding(26).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).cinemaFocusable { model.openSources(item, episode: episode) }
            }
        }.frame(width: 1250).padding(.top, 32)
    }
}

struct OfflineScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ZStack {
            Backdrop(item: model.hero, blurred: true)
            VStack(spacing: 28) {
                Image(systemName: "wifi.slash").font(.system(size: 45, weight: .light)).foregroundStyle(Cinema.muted)
                Eyebrow(text: "A quiet moment")
                DisplayTitle(text: "You're offline.", size: 64)
                Text("There are no saved titles or videos to show yet.\nYou can still open a film from your Mac.")
                    .font(.system(size: 25)).multilineTextAlignment(.center).foregroundStyle(Cinema.muted)
                HStack(spacing: 20) {
                    CinemaAction(title: "Open a film", icon: "folder", primary: true) { model.openLocalFile() }.frame(width: 250)
                    CinemaAction(title: "Try again", icon: "arrow.clockwise") { model.loadCatalog() }.frame(width: 230)
                }
            }.padding(64).background(FrostedSurface())
        }
    }
}

struct LoadingCatalogScreen: View {
    var body: some View {
        VStack(spacing: 24) {
            ProgressView().controlSize(.large)
            DisplayTitle(text: "Finding your next good evening.", size: 48)
            Text("Your library will be right here.").font(.system(size: 24)).foregroundStyle(Cinema.muted)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
