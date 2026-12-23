import Foundation
import NocturneCore

final class SourceAggregationTests {
    let hash = "0123456789abcdef0123456789abcdef01234567"
    func testSameTorrentAndFileMergeAcrossProvidersAndPreserveTrackers() {
        let a = SourceOption(hash: hash.uppercased(), fileIndex: 2, title: "4K", provider: "A", trackers: ["udp://a:80"])!
        let b = SourceOption(hash: hash, fileIndex: 2, title: "2160p", provider: "B", trackers: ["udp://b:80"])!
        let result = SourceMerge.deduplicate([a,b])
        expectEqual(result.count, 1); expectEqual(result[0].providers, ["A","B"])
        expectEqual(result[0].trackers, ["udp://a:80","udp://b:80"])
    }
    func testDifferentFilesAndUnspecifiedLargestFileRemainDistinct() {
        let files = [nil, 0, 1].map { SourceOption(hash: hash, fileIndex: $0, title: "Film", provider: "A")! }
        expectEqual(SourceMerge.deduplicate(files).count, 3)
    }
    func testBase32AndHexIdentifySameDigest() {
        expectEqual(TorrentIdentity.hex(String(repeating: "A", count: 32)), String(repeating: "0", count: 40))
        expectNil(TorrentIdentity.hex(String(repeating: "8", count: 32)))
    }
    func testFreeAdapterRejectsPaidAndURLOnlyStreams() throws {
        let data = Data(#"[{"name":"RD+","url":"https://paid.invalid"},{"name":"Debrid","infoHash":"0123456789abcdef0123456789abcdef01234567"},{"name":"1080p","infoHash":"0123456789abcdef0123456789abcdef01234567","fileIdx":0}]"#.utf8)
        let streams = try JSONDecoder().decode([AddonStream].self, from: data)
        expectEqual(streams.compactMap { $0.freeSource(provider: "A") }.count, 1)
    }
    func testOneFailedProviderDoesNotDiscardAnotherProvidersResults() async {
        let hash = hash
        let result = await SourceMerge.collect(providers: ["slow", "working"]) { provider in
            if provider == "slow" { throw URLError(.timedOut) }
            return [SourceOption(hash: hash, title: "Film", provider: provider)!]
        }
        expectEqual(result.sources.count, 1); expectNotNil(result.failures["slow"])
    }
    func testCatalogMergesIDsWithoutConflatingRemakesOrMediaKinds() {
        let a = MediaItem(id: "tmdb:1", title: "Film", imdbID: "tt1", tmdbID: 1)
        let b = MediaItem(id: "imdb:tt1", title: "Film", imdbID: "tt1")
        let c = MediaItem(id: "imdb:tt2", title: "Film", imdbID: "tt2")
        expectEqual(CatalogMerge.deduplicate([a,b,c]).count, 2)
    }
}
