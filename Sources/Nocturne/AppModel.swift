import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NocturneCore

enum MainTab: String, CaseIterable {
    case cinema = "Cinema", series = "Series", documentaries = "Documentaries", discover = "Discover", library = "My library"
}
enum Panel: Identifiable {
    case sources, reviews, settings, editProfile(Profile?), unlock(Profile), subtitles
    var id: String {
        switch self { case .sources: return "sources"; case .reviews: return "reviews"; case .settings: return "settings"
        case .editProfile(let p): return "profile-\(p?.id ?? "new")"; case .unlock(let p): return "unlock-\(p.id)"; case .subtitles: return "subtitles" }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var welcomed = false
    @Published var profiles: [Profile] = []
    @Published var profile: Profile?
    @Published var tab: MainTab = .cinema
    @Published var hero = MediaItem(id: "empty", title: "Your cinema awaits.")
    @Published var catalog: [MediaItem] = []
    @Published var localVideos: [LocalVideo] = []
    @Published var detail: MediaItem?
    @Published var panel: Panel?
    @Published var saved: Set<String> = []
    @Published var progress: [ViewingProgress] = []
    @Published var searchText = ""
    @Published var searchResults: [MediaItem] = []
    @Published var searching = false
    @Published var loadingCatalog = false
    @Published var providerMessage: String?
    @Published var notice: String?
    @Published var startupError: String?
    @Published var reviews: [Review] = []
    @Published var episodes: [Episode] = []
    @Published var reviewLoading = false
    @Published var episodeLoading = false
    @Published var managingProfiles = false
    @Published var playerItem: MediaItem?
    @Published var preparing = false
    @Published var preparationMessage = ""
    @Published var cacheGB = 50
    @Published var uploadMB = 2
    @Published var downloadMB = 0
    @Published var reduceMotion = false
    @Published var deviceUnlock = false
    @Published var sources: [SourceOption] = []
    @Published var sourceFailures: [String: String] = [:]
    @Published var sourceLoading = false
    @Published var sourceItem: MediaItem?
    @Published var selectedSeason = 1
    @Published var selectedEpisode = 1
    @Published var addonProviders = AddonProvider.defaults
    @Published var documentaries: [MediaItem] = []
    @Published var documentaryLoading = false
    @Published var documentaryFailures: [String: String] = [:]
    @Published var documentaryPage = 0
    @Published var deviceAuthorized = false
    @Published var viewingQuality: ViewingQuality = .auto
    @Published var activeSourceLabel = ""
    @Published var sourcesSavedAt: Date?
    @Published var youtubeSession: YouTubeSession?
    @Published var youtubeEnded = false
    let vault = CredentialVault()
    let player = PlayerController()
    let torrent = TorrentController()
    private var database: LocalDatabase?
    private var cache: [MediaItem] = []
    private var catalogTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var preparationTask: Task<Void, Never>?
    private var sourceTask: Task<Void, Never>?
    private var lastProgressSave: Date = .distantPast
    private var fallbackCandidates: [SourceOption] = []
    private var playbackMonitor: Task<Void, Never>?
    private struct CachedSources: Codable { var date: Date; var sources: [SourceOption] }
    private var cachedSources: [String: CachedSources] = [:]
    private var sourceRequestID = UUID()

    init() {
        do {
            let custom = ProcessInfo.processInfo.environment["NOCTURNE_DATA_DIR"].map { URL(fileURLWithPath: $0).appendingPathComponent("library.sqlite") }
            let db = try LocalDatabase(url: custom ?? LocalDatabase.defaultURL())
            database = db
            profiles = try db.profiles()
            if profiles.isEmpty {
                try db.saveProfile(Profile(name: "My profile"))
                profiles = try db.profiles()
            }
            welcomed = try db.setting("welcomed") == "true"
            cache = try db.cachedMedia()
            documentaries = cache.filter { $0.publisher != nil || $0.genres.contains("Documentary") }
            let byID = Dictionary(cache.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            if let raw = try db.setting("homeCatalog"), let data = raw.data(using: .utf8), let ids = try? JSONDecoder().decode([String].self, from: data) {
                catalog = ids.compactMap { byID[$0] }
            } else { catalog = Array(cache.reversed()).filter { !$0.synopsis.isEmpty } }
            if catalog.isEmpty { catalog = Array(cache.reversed()) }
            hero = catalog.first ?? hero
            if let raw = try db.setting("localVideos"), let data = raw.data(using: .utf8),
               let videos = try? JSONDecoder().decode([LocalVideo].self, from: data) {
                localVideos = videos.filter { FileManager.default.fileExists(atPath: $0.path) }
            }
            cacheGB = Int(try db.setting("cacheGB") ?? "50") ?? 50
            uploadMB = Int(try db.setting("uploadMB") ?? "2") ?? 2
            downloadMB = Int(try db.setting("downloadMB") ?? "0") ?? 0
            reduceMotion = try db.setting("reduceMotion") == "true"
            deviceUnlock = try db.setting("deviceUnlock") == "true"
            viewingQuality = ViewingQuality(rawValue: try db.setting("viewingQuality") ?? "Auto") ?? .auto
            if let raw = try db.setting("addons"), let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([AddonProvider].self, from: data) { addonProviders = decoded }
            if try db.setting("directAdaptersVersion") == nil {
                for provider in AddonProvider.defaults where provider.kind != nil && !addonProviders.contains(where: { $0.id == provider.id }) { addonProviders.append(provider) }
                try db.setSetting("directAdaptersVersion", value: "1")
                try db.setSetting("addons", value: String(decoding: JSONEncoder().encode(addonProviders), as: UTF8.self))
            }
            if let raw = try db.setting("sourceCache"), let data = raw.data(using: .utf8) {
                cachedSources = (try? JSONDecoder().decode([String: CachedSources].self, from: data)) ?? [:]
            }
        } catch { startupError = error.localizedDescription }
        indexBufferedVideos()
        player.onProgress = { [weak self] position, duration in self?.recordProgress(position: position, duration: duration) }
    }
    var allMedia: [MediaItem] {
        CatalogMerge.deduplicate(catalog + cache + localVideos.map(\.item))
    }
    var continueWatching: [MediaItem] {
        progress.filter { $0.position > 0 && !$0.isComplete }.compactMap { p in allMedia.first { $0.id == p.mediaID } }
    }
    var libraryItems: [MediaItem] { allMedia.filter { saved.contains($0.id) } }
    var visibleItems: [MediaItem] { catalog.filter { tab != .series || $0.kind == .series } }
    var hasAvailableContent: Bool { !catalog.isEmpty || !localVideos.isEmpty }
    var tmdb: TMDBClient { TMDBClient(token: vault.read("tmdb") ?? "") }
    var subtitles: OpenSubtitlesClient { .init(key: vault.read("opensubtitles") ?? "", token: vault.read("opensubtitlesToken") ?? "") }

    func finishWelcome() {
        Task {
            do {
                if deviceUnlock {
                    guard try await CredentialVault.authenticate(reason: "Unlock your Nocturne library.") else { return }
                }
                deviceAuthorized = true
                try database?.setSetting("welcomed", value: "true"); welcomed = true
            } catch { notice = error.localizedDescription }
        }
    }
    func unlockDevice() {
        Task {
            do { deviceAuthorized = try await CredentialVault.authenticate(reason: "Unlock your Nocturne library.") }
            catch { notice = error.localizedDescription }
        }
    }
    func chooseProfile(_ p: Profile, unlocked: Bool = false) {
        if vault.hasPasscode(profileID: p.id) && !unlocked { panel = .unlock(p); return }
        profile = p; panel = nil; managingProfiles = false
        refreshLocalState(); loadCatalog()
    }
    func switchProfile() { stopPlayback(); profile = nil; detail = nil; panel = nil }
    func refreshLocalState() {
        guard let id = profile?.id else { return }
        do {
            saved = try database?.savedIDs(profileID: id) ?? []
            progress = try database?.progress(profileID: id) ?? []
        } catch { notice = error.localizedDescription }
    }
    func saveProfile(_ p: Profile, pin: String, confirmation: String, locked: Bool) throws {
        guard let database else { throw DatabaseError.operation("Local storage is unavailable.") }
        if locked && !pin.isEmpty {
            guard pin.utf8.count == 6, pin.utf8.allSatisfy({ (48...57).contains($0) }) else { throw VaultError.badPasscode }
            guard pin == confirmation else { throw VaultError.mismatch }
        }
        if locked && pin.isEmpty && !vault.hasPasscode(profileID: p.id) { throw VaultError.badPasscode }
        try database.saveProfile(p)
        if locked && !pin.isEmpty { try vault.setPasscode(pin, confirmation: confirmation, profileID: p.id) }
        if !locked && vault.hasPasscode(profileID: p.id) { try vault.removePasscode(profileID: p.id) }
        profiles = try database.profiles()
        if profile?.id == p.id { profile = p }
        panel = nil
    }
    func toggleSaved(_ item: MediaItem) {
        guard let id = profile?.id else { return }
        do {
            try database?.cacheMedia([item])
            cache = try database?.cachedMedia() ?? cache
            if catalog.isEmpty { catalog = cache; hero = item }
            try database?.setSaved(!saved.contains(item.id), mediaID: item.id, profileID: id)
            cache = try database?.cachedMedia() ?? cache
            refreshLocalState()
        } catch { notice = error.localizedDescription }
    }
    func showDetails(_ item: MediaItem) {
        detail = item; hero = item; reviews = []; episodes = []; panel = nil; selectedSeason = 1; selectedEpisode = 1
        guard item.imdbID != nil else { return }
        Task {
            do {
                let (base, videos) = try await CinemetaClient().details(item)
                guard detail?.id == item.id else { return }
                detail = base; hero = base; episodes = videos
                try database?.cacheMedia([base])
            } catch { providerMessage = error.localizedDescription }
        }
    }
    func loadCatalog() {
        catalogTask?.cancel(); loadingCatalog = true; providerMessage = nil
        catalogTask = Task {
            defer { loadingCatalog = false }
            do {
                let result = try await CinemetaClient().popular()
                guard !Task.isCancelled else { return }
                catalog = result; hero = result.first ?? hero
                try database?.cacheMedia(result); cache = try database?.cachedMedia() ?? []
                let ids = try JSONEncoder().encode(result.map(\.id))
                try database?.setSetting("homeCatalog", value: String(decoding: ids, as: UTF8.self))
            } catch is CancellationError {} catch {
                if catalog.isEmpty { catalog = cache.filter { !$0.isPreview } }
                if let first = catalog.first { hero = first }
                providerMessage = hasAvailableContent ? "Offline · Your saved titles and available videos are still here." : "The catalog is unavailable. Open a video from your Mac, or try again."
            }
        }
    }
    func search() {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { searchResults = []; searching = false; return }
        searching = true
        searchTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(300))
                let result = try await CinemetaClient().search(query)
                guard !Task.isCancelled else { return }
                searchResults = result; searching = false
                try database?.cacheMedia(result)
            } catch is CancellationError {} catch {
                searching = false
                searchResults = allMedia.filter { ($0.title + " " + $0.genres.joined(separator: " ")).localizedCaseInsensitiveContains(query) }
                providerMessage = "Search is offline. Showing matches saved on this Mac."
            }
        }
    }
    func openSources(_ item: MediaItem, episode: Episode? = nil) {
        sourceTask?.cancel(); sourceItem = item; sources = []; sourcesSavedAt = nil; sourceFailures = [:]; panel = .sources
        let requestID = UUID(); sourceRequestID = requestID
        if let episode { selectedSeason = episode.season; selectedEpisode = episode.number }
        guard !item.isPreview, item.imdbID != nil else { sourceLoading = false; return }
        sourceLoading = true
        let season = selectedSeason, number = selectedEpisode, providers = addonProviders
        let key = "\(item.imdbID ?? item.id):\(item.kind.rawValue):\(season):\(number)"
        if let saved = cachedSources[key] { sources = saved.sources; sourcesSavedAt = saved.date }
        sourceTask = Task {
            let result = await FreeSourceClient(providers: providers).sources(item: item, season: season, episode: number) { [model = self] partial in
                await MainActor.run {
                    guard model.sourceRequestID == requestID else { return }
                    if !partial.sources.isEmpty { model.sources = partial.sources }
                    model.sourceFailures = partial.failures
                }
            }
            guard !Task.isCancelled else { return }
            if !result.sources.isEmpty || result.failures.isEmpty { sources = result.sources }
            sourceFailures = result.failures; sourceLoading = false
            if !result.sources.isEmpty {
                sourcesSavedAt = Date(); cachedSources[key] = CachedSources(date: Date(), sources: result.sources)
                if cachedSources.count > 150, let oldest = cachedSources.min(by: { $0.value.date < $1.value.date })?.key { cachedSources.removeValue(forKey: oldest) }
                if let data = try? JSONEncoder().encode(cachedSources) {
                    try? database?.setSetting("sourceCache", value: String(decoding: data, as: UTF8.self))
                }
            }
        }
    }
    func playSource(_ source: SourceOption) {
        fallbackCandidates = []
        beginSource(source)
    }
    func playBestSource() {
        let ranked = SourceSelection.rank(sources, quality: viewingQuality)
        guard let first = ranked.first else {
            notice = "No source reports \(viewingQuality.rawValue) quality. Choose another quality or select a source manually."; return
        }
        fallbackCandidates = Array(ranked.dropFirst().prefix(4))
        beginSource(first)
    }
    private func beginSource(_ source: SourceOption, resumeAt: Double? = nil) {
        guard var item = sourceItem else { return }
        if item.kind == .series {
            item.id += ":\(selectedSeason):\(selectedEpisode)"
            item.title += " · S\(selectedSeason) E\(selectedEpisode)"
        }
        activeSourceLabel = "\(source.reportedHeight.map { $0 == 2160 ? "4K" : "\($0)p" } ?? "Source") · \(source.providers.joined(separator: " + "))"
        start(.magnet(source.magnet), item: item, fileIndex: source.fileIndex, resumeAt: resumeAt, automatic: true)
    }
    func chooseQuality(_ quality: ViewingQuality) {
        viewingQuality = quality
        try? database?.setSetting("viewingQuality", value: quality.rawValue)
    }
    func rememberVideo(_ url: URL, item: MediaItem, complete: Bool? = nil, torrentURL: URL? = nil, fileIndex: Int? = nil) {
        let prior = localVideos.first(where: { $0.path == url.path })
        let isComplete = complete ?? prior?.isComplete ?? true
        localVideos.removeAll { $0.item.id == item.id || $0.path == url.path }
        localVideos.insert(LocalVideo(item: item, path: url.path, complete: isComplete, torrentPath: torrentURL?.path ?? prior?.torrentPath, fileIndex: fileIndex ?? prior?.fileIndex), at: 0)
        do {
            let data = try JSONEncoder().encode(localVideos)
            try database?.setSetting("localVideos", value: String(decoding: data, as: UTF8.self))
            try database?.cacheMedia([item])
            cache = try database?.cachedMedia() ?? cache
            if catalog.isEmpty { catalog = cache; hero = item }
        } catch { notice = error.localizedDescription }
    }
    private func indexBufferedVideos() {
        guard let root = try? TorrentController.cacheDirectory(),
              let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey], options: [.skipsHiddenFiles]) else { return }
        let extensions: Set<String> = ["mkv", "mp4", "webm", "m4v", "mov", "avi"]
        for case let url as URL in files {
            guard extensions.contains(url.pathExtension.lowercased()), !localVideos.contains(where: { $0.path == url.path }),
                  let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]), (values.totalFileAllocatedSize ?? 0) > 64_000,
                  let file = try? FileHandle(forReadingFrom: url) else { continue }
            let header = (try? file.read(upToCount: 16)) ?? Data()
            try? file.close()
            let recognizable = header.starts(with: [0x1a,0x45,0xdf,0xa3]) || String(data: header.dropFirst(4).prefix(4), encoding: .ascii) == "ftyp" || header.starts(with: Data("RIFF".utf8))
            guard recognizable else { continue }
            let item = MediaItem(id: "buffer:\(url.path)", title: url.deletingPathExtension().lastPathComponent, genres: ["On this Mac"])
            localVideos.append(LocalVideo(item: item, path: url.path, complete: false))
        }
        if catalog.isEmpty, let first = localVideos.first { hero = first.item }
    }
    func playAvailable(_ item: MediaItem) {
        if let id = item.youtubeID { youtubeEnded = false; youtubeSession = YouTubeSession(videoID: id, title: item.title, movie: nil); panel = nil; return }
        if let video = localVideos.first(where: { $0.item.id == item.id }), FileManager.default.fileExists(atPath: video.path) {
            if !video.isComplete, let torrent = video.torrentPath, FileManager.default.fileExists(atPath: torrent) {
                start(.torrentFile(URL(fileURLWithPath: torrent)), item: item, fileIndex: video.fileIndex)
            } else { start(.file(URL(fileURLWithPath: video.path)), item: item) }
        } else { openSources(item) }
    }
    func openTrailer(_ item: MediaItem) {
        if let id = item.trailerID { showTrailer(id: id, item: item); return }
        Task {
            do {
                if let key = try await tmdb.trailer(item) { showTrailer(id: key, item: item) }
                else { notice = "No trailer is available for this title." }
            } catch { notice = error.localizedDescription }
        }
    }
    private func showTrailer(id: String, item: MediaItem) {
        panel = nil; youtubeEnded = false; youtubeSession = YouTubeSession(videoID: id, title: "\(item.title) · Trailer", movie: item)
    }
    func watchAfterTrailer(_ item: MediaItem) {
        youtubeSession = nil; youtubeEnded = false
        if localVideos.contains(where: { $0.item.id == item.id }) { playAvailable(item); return }
        sourceItem = item; preparing = true; preparationMessage = "Finding the best \(viewingQuality.rawValue) source."
        Task {
            let result = await FreeSourceClient(providers: addonProviders).sources(item: item, season: selectedSeason, episode: selectedEpisode)
            guard preparing else { return }
            sources = result.sources; sourceFailures = result.failures; preparing = false
            if sources.isEmpty { openSources(item) } else { playBestSource() }
        }
    }
    func loadDocumentaries(more: Bool = false) {
        guard !documentaryLoading else { return }
        documentaryLoading = true
        if !more { documentaryPage = 0 }
        let skip = documentaryPage * 50
        Task {
            defer { documentaryLoading = false }
            async let films = Result.capture { try await CinemetaClient().documentaries(skip: skip) }
            async let publishers = Result.capture { try await DocumentaryClient().latest() }
            let (f, p) = await (films, publishers)
            var items: [MediaItem] = more ? documentaries : []
            documentaryFailures = [:]
            switch f { case .success(let value): items += value; documentaryPage += 1
            case .failure(let error): documentaryFailures["Film catalog"] = error.localizedDescription }
            switch p { case .success(let value): items += value
            case .failure(let error): documentaryFailures["Publishers"] = error.localizedDescription }
            if !items.isEmpty {
                documentaries = CatalogMerge.deduplicate(items)
                try? database?.cacheMedia(documentaries); cache = (try? database?.cachedMedia()) ?? cache
            }
        }
    }
    func editProfile(_ item: Profile?) {
        guard let item, vault.hasPasscode(profileID: item.id) else { panel = .editProfile(item); return }
        Task {
            do { if try await CredentialVault.authenticate(reason: "Manage this protected Nocturne profile.") { panel = .editProfile(item) } }
            catch { notice = error.localizedDescription }
        }
    }
    func deleteProfile(_ item: Profile) throws {
        try database?.deleteProfile(item.id); try vault.removePasscode(profileID: item.id)
        profiles = try database?.profiles() ?? profiles
        if profile?.id == item.id { switchProfile() }
        panel = nil
    }
    func loadReviews() {
        guard let item = detail else { return }
        panel = .reviews; reviews = []; providerMessage = nil
        if item.isPreview { return }
        reviewLoading = true
        Task {
            defer { reviewLoading = false }
            do { reviews = try await tmdb.reviews(item) } catch { providerMessage = error.localizedDescription }
        }
    }
    private func loadEpisodes(_ item: MediaItem) {
        episodeLoading = true
        Task {
            defer { episodeLoading = false }
            do { let result = try await tmdb.episodes(item); if detail?.id == item.id { episodes = result } }
            catch { providerMessage = error.localizedDescription }
        }
    }
    func openLocalFile() {
        if deviceUnlock && !deviceAuthorized { unlockDevice(); return }
        let picker = NSOpenPanel()
        picker.title = "Open a film"; picker.canChooseDirectories = false
        picker.allowedContentTypes = [.movie, .video, .mpeg4Movie, UTType(filenameExtension: "mkv") ?? .data, UTType(filenameExtension: "torrent") ?? .data]
        picker.begin { [weak self] response in
            guard response == .OK, let url = picker.url else { return }
            Task { @MainActor in
                guard let self else { return }
                let item = self.detail ?? MediaItem(id: "local:\(url.path)", title: url.deletingPathExtension().lastPathComponent, genres: ["On this Mac"])
                if url.pathExtension.lowercased() != "torrent" { self.rememberVideo(url, item: item) }
                self.start(url.pathExtension.lowercased() == "torrent" ? .torrentFile(url) : .file(url), item: item)
            }
        }
    }
    func start(_ source: PlaybackSource, item: MediaItem, fileIndex: Int? = nil, resumeAt: Double? = nil, automatic: Bool = false) {
        if !automatic { fallbackCandidates = []; activeSourceLabel = ""; sourceItem = item }
        let previous = preparationTask
        previous?.cancel(); playbackMonitor?.cancel()
        panel = nil; preparing = true
        preparationMessage = "Getting your film ready."
        preparationTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                let url: URL
                var headers: [String: String] = [:]
                switch source {
                case .file(let file): url = file; rememberVideo(file, item: item)
                case .remote(let file): url = file
                case .magnet, .torrentFile:
                    preparationMessage = "Connecting to peers on this Mac."
                    url = try await torrent.prepare(source, selectedFile: fileIndex, downloadMB: downloadMB, uploadMB: uploadMB, cacheGB: cacheGB)
                    headers = torrent.headers
                    torrent.onComplete = { [weak self] file in self?.rememberVideo(file, item: item, complete: true) }
                    torrent.onBuffered = { [weak self] file, metadata, index in
                        self?.rememberVideo(file, item: item, complete: false, torrentURL: metadata, fileIndex: index)
                    }
                }
                guard !Task.isCancelled else { return }
                let position = resumeAt ?? progress.first { $0.mediaID == item.id && !$0.isComplete }?.position ?? 0
                recordProgress(position: player.position, duration: player.duration, force: true)
                try player.open(url, headers: headers, resumeAt: position)
                playerItem = item; preparing = false
                try database?.cacheMedia([item]); cache = try database?.cachedMedia() ?? cache
                monitorPlayback()
            } catch is CancellationError {} catch {
                torrent.stop(); preparing = false
                if !fallbackCandidates.isEmpty { advanceSource(resumeAt: resumeAt ?? 0) }
                else { notice = error.localizedDescription }
            }
        }
    }
    private func monitorPlayback() {
        playbackMonitor?.cancel()
        playbackMonitor = Task {
            var stalledSince: Date?
            while !Task.isCancelled, playerItem != nil {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if (player.buffering && !player.paused) || player.failure != nil {
                    if stalledSince == nil { stalledSince = Date() }
                    if player.failure != nil || Date().timeIntervalSince(stalledSince!) > 25 {
                        if !fallbackCandidates.isEmpty { advanceSource(resumeAt: player.position) }
                        else if player.failure == nil { player.failure = "This source is taking too long to buffer. Choose another source or a different quality." }
                        return
                    }
                } else { stalledSince = nil }
            }
        }
    }
    private func advanceSource(resumeAt: Double) {
        guard !fallbackCandidates.isEmpty else { return }
        let next = fallbackCandidates.removeFirst()
        beginSource(next, resumeAt: resumeAt)
        preparationMessage = "Trying another \(viewingQuality.rawValue) source."
    }
    func cancelPreparation() { preparationTask?.cancel(); torrent.stop(); preparing = false }
    func stopPlayback() {
        playbackMonitor?.cancel(); playbackMonitor = nil; preparationTask?.cancel()
        fallbackCandidates = []
        recordProgress(position: player.position, duration: player.duration, force: true)
        player.stop(); torrent.stop(); playerItem = nil; panel = nil; refreshLocalState()
    }
    private func recordProgress(position: Double, duration: Double, force: Bool = false) {
        guard let item = playerItem, let profile else { return }
        guard force || Date().timeIntervalSince(lastProgressSave) > 5 else { return }
        guard duration > 0 else { return }
        lastProgressSave = Date()
        do { try database?.saveProgress(.init(profileID: profile.id, mediaID: item.id, position: position, duration: duration)) }
        catch { notice = "Viewing progress could not be saved. \(error.localizedDescription)" }
    }
    func savePreferences() {
        do {
            for (key, value) in [("cacheGB", String(cacheGB)), ("uploadMB", String(uploadMB)), ("downloadMB", String(downloadMB)),
                                 ("reduceMotion", String(reduceMotion)), ("deviceUnlock", String(deviceUnlock))] {
                try database?.setSetting(key, value: value)
            }
            let addons = try JSONEncoder().encode(addonProviders)
            try database?.setSetting("addons", value: String(decoding: addons, as: UTF8.self))
            try database?.setSetting("viewingQuality", value: viewingQuality.rawValue)
            notice = "Preferences saved on this Mac."
        } catch { notice = error.localizedDescription }
    }
    func escape() {
        if youtubeSession != nil { youtubeSession = nil; youtubeEnded = false }
        else if preparing { cancelPreparation() }
        else if panel != nil { panel = nil }
        else if playerItem != nil { stopPlayback() }
        else if detail != nil { detail = nil }
        else if managingProfiles { managingProfiles = false }
    }
}
