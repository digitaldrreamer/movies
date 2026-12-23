import Foundation
import CoreGraphics
import NocturneCore

// Command Line Tools omit XCTest. This runner exercises the same core contracts
// without requiring a multi-gigabyte Xcode installation.
private var failures: [String] = []
func expectEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, file: String = #fileID, line: Int = #line) {
    do { let lhs = try a(), rhs = try b(); if lhs != rhs { failures.append("\(file):\(line): \(lhs) != \(rhs)") } }
    catch { failures.append("\(file):\(line): \(error)") }
}
func expectTrue(_ a: @autoclosure () throws -> Bool, file: String = #fileID, line: Int = #line) { expectEqual(try a(), true, file: file, line: line) }
func expectNil<T>(_ a: @autoclosure () -> T?, file: String = #fileID, line: Int = #line) { if a() != nil { failures.append("\(file):\(line): Expected nil") } }
func expectNotNil<T>(_ a: @autoclosure () -> T?, file: String = #fileID, line: Int = #line) { if a() == nil { failures.append("\(file):\(line): Expected a value") } }
func expectThrows<T>(_ a: @autoclosure () throws -> T, file: String = #fileID, line: Int = #line) {
    do { _ = try a(); failures.append("\(file):\(line): Expected an error") } catch {}
}
func expectNoThrow<T>(_ a: @autoclosure () throws -> T, file: String = #fileID, line: Int = #line) {
    do { _ = try a() } catch { failures.append("\(file):\(line): Unexpected error: \(error)") }
}

@main
struct CheckRunner {
    static func main() async throws {
        let state = LocalStateTests(), sources = SourceAggregationTests()
        let cases: [(String, () throws -> Void)] = [
            ("profile isolation", state.testWatchlistsAndProgressStaySeparateBetweenProfiles),
            ("persistence", state.testLibrarySurvivesReopeningDatabase),
            ("profile deletion scope", state.testDeletingAProfileCascadesOnlyItsData),
            ("SQL parameter binding", state.testProfileNamesCannotInjectSQLAndEmptyNamesAreRejected),
            ("progress bounds", state.testProgressClampsInvalidAndOutOfRangeValues),
            ("metadata identities", state.testProviderCatalogRoundTripsIdentifiers),
            ("source validation", state.testSourcesValidateBeforeReachingAnyPlayerOrProcess),
            ("subtitle timing", state.testSubtitleTimingParsesCRLFAndIgnoresMalformedBlocks),
            ("cross-provider deduplication", sources.testSameTorrentAndFileMergeAcrossProvidersAndPreserveTrackers),
            ("torrent file identity", sources.testDifferentFilesAndUnspecifiedLargestFileRemainDistinct),
            ("BTIH encodings", sources.testBase32AndHexIdentifySameDigest),
            ("paid source exclusion", sources.testFreeAdapterRejectsPaidAndURLOnlyStreams),
            ("catalog deduplication", sources.testCatalogMergesIDsWithoutConflatingRemakesOrMediaKinds)
        ]
        for (name, run) in cases {
            let before = failures.count
            do { try run() } catch { failures.append("\(name): \(error)") }
            print("\(failures.count == before ? "PASS" : "FAIL") \(name)")
        }
        await sources.testOneFailedProviderDoesNotDiscardAnotherProvidersResults()
        print("Checked partial provider failure")
        let hash = "0123456789abcdef0123456789abcdef01234567"
        let high = SourceOption(hash: hash, title: "4K", detail: "👤 100", provider: "A")!
        let hd = SourceOption(hash: hash, fileIndex: 1, title: "1080p", detail: "👤 2", provider: "B")!
        expectEqual(SourceSelection.rank([high, hd], quality: .fullHD).map(\.id), [hd.id])
        expectTrue(SourceSelection.rank([high], quality: .hd).isEmpty)
        print("Checked exact quality and no silent downgrade")
        for (w,h) in [(1120.0,700.0),(1280,800),(1920,1080),(2560,1600),(3008,1080),(3440,1440),(3840,1080),(5120,1440)] {
            let layout = WindowLayout(width: w, height: h)
            expectTrue(layout.canvasWidth >= 1600 - 0.01)
            expectTrue(layout.canvasHeight >= 1080 - 0.01)
            expectTrue(abs(layout.canvasWidth * layout.scale - w) < 0.01)
            expectTrue(layout.columns(cardWidth: 270) >= 4)
        }
        expectTrue(WindowLayout(width: 3440, height: 1440).columns(cardWidth: 270) > WindowLayout(width: 1920, height: 1080).columns(cardWidth: 270))
        print("Checked eight window sizes including ultrawide")
        let origin = FocusTarget(id: "center", frame: CGRect(x: 100, y: 100, width: 50, height: 50))
        let right = FocusTarget(id: "right", frame: CGRect(x: 200, y: 100, width: 50, height: 50))
        let down = FocusTarget(id: "down", frame: CGRect(x: 100, y: 220, width: 50, height: 50))
        let diagonal = FocusTarget(id: "diagonal", frame: CGRect(x: 240, y: 160, width: 50, height: 50))
        expectEqual(SpatialFocus.next(from: origin, targets: [right, down, diagonal], x: 1, y: 0), "right")
        expectEqual(SpatialFocus.next(from: origin, targets: [right, down, diagonal], x: 0, y: 1), "down")
        expectNil(SpatialFocus.next(from: origin, targets: [right, down], x: -1, y: 0))
        print("Checked spatial focus direction, alignment and boundaries")
        if failures.isEmpty { print("All 20 core checks passed.") }
        else { failures.forEach { print("FAIL \($0)") }; exit(1) }
    }
}
