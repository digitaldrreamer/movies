import Foundation
import NocturneCore

final class LocalStateTests {
    private func database() throws -> LocalDatabase { try LocalDatabase(url: URL(fileURLWithPath: ":memory:")) }
    func testWatchlistsAndProgressStaySeparateBetweenProfiles() throws {
        let db = try database(), a = Profile(name: "Sara"), b = Profile(name: "Mathew")
        try db.saveProfile(a); try db.saveProfile(b)
        try db.setSaved(true, mediaID: "movie:42", profileID: a.id)
        try db.saveProgress(.init(profileID: a.id, mediaID: "movie:42", position: 61, duration: 120))
        expectEqual(try db.savedIDs(profileID: a.id), ["movie:42"])
        expectTrue(try db.savedIDs(profileID: b.id).isEmpty)
        expectTrue(try db.progress(profileID: b.id).isEmpty)
        expectEqual(try db.progress(profileID: a.id).first?.position, 61)
    }
    func testLibrarySurvivesReopeningDatabase() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.sqlite"), p = Profile(name: "Aeena")
        do {
            let db = try LocalDatabase(url: url)
            try db.saveProfile(p); try db.setSaved(true, mediaID: "movie:17", profileID: p.id)
            try db.setSetting("subtitleLanguage", value: "fr")
        }
        let reopened = try LocalDatabase(url: url)
        expectEqual(try reopened.profiles(), [p])
        expectEqual(try reopened.savedIDs(profileID: p.id), ["movie:17"])
        expectEqual(try reopened.setting("subtitleLanguage"), "fr")
    }
    func testDeletingAProfileCascadesOnlyItsData() throws {
        let db = try database(), a = Profile(name: "A"), b = Profile(name: "B")
        try db.saveProfile(a); try db.saveProfile(b)
        try db.setSaved(true, mediaID: "movie:1", profileID: a.id)
        try db.deleteProfile(a.id)
        expectEqual(try db.profiles(), [b])
        expectTrue(try db.savedIDs(profileID: a.id).isEmpty)
        expectThrows(try db.deleteProfile(b.id))
    }
    func testProfileNamesCannotInjectSQLAndEmptyNamesAreRejected() throws {
        let db = try database(), p = Profile(name: "Sara'); DROP TABLE profiles;--")
        try db.saveProfile(p)
        expectEqual(try db.profiles().first?.name, p.name)
        expectThrows(try db.saveProfile(Profile(name: "   ")))
    }
    func testProgressClampsInvalidAndOutOfRangeValues() {
        expectEqual(ViewingProgress(profileID: "a", mediaID: "m", position: 200, duration: 100).fraction, 1)
        expectEqual(ViewingProgress(profileID: "a", mediaID: "m", position: -.infinity, duration: .nan).position, 0)
        expectEqual(ViewingProgress(profileID: "a", mediaID: "m", position: -4, duration: 100).fraction, 0)
    }
    func testProviderCatalogRoundTripsIdentifiers() throws {
        let db = try database(), item = MediaItem(id: "movie:42", title: "A film", imdbID: "tt12345", tmdbID: 42)
        try db.cacheMedia([item])
        expectEqual(try db.cachedMedia(), [item])
    }
    func testSourcesValidateBeforeReachingAnyPlayerOrProcess() throws {
        expectEqual(try PlaybackSource.parse(" https://example.com/film.mp4 "), .remote(URL(string: "https://example.com/film.mp4")!))
        expectThrows(try PlaybackSource.parse("javascript:alert(1)"))
        expectThrows(try PlaybackSource.parse("https://user:password@example.com/movie"))
        expectThrows(try PlaybackSource.parse("magnet:?xt=urn:btih:bad"))
        expectNoThrow(try PlaybackSource.parse("magnet:?xt=urn:btih:0123456789012345678901234567890123456789"))
    }
    func testSubtitleTimingParsesCRLFAndIgnoresMalformedBlocks() {
        let cues = SubtitleText.parseSRT("1\r\n00:00:01,200 --> 00:00:03,400\r\n<i>Hello</i>\r\n\r\n2\r\nbad --> timing\r\nSkip")
        expectEqual(cues.count, 1)
        expectEqual(cues.first?.start, 1.2)
        expectEqual(cues.first?.text, "Hello")
    }
}
