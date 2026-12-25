import Darwin
import Foundation
import XCTest
@testable import RiffvelioData
import RiffvelioDomain

final class VectorCacheTests: XCTestCase {
    // Run in a separate process to isolate the peak resident size.
    // RIFFVELIO_BENCH=1 swift test -c release --filter VectorCacheTests.testVectorMemory
    func testVectorMemory() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RIFFVELIO_BENCH"] == "1", "Run with RIFFVELIO_BENCH=1")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try Library(directory: root)
        let folder = root.appendingPathComponent("Music")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = try await library.add(folder, automatic: false)
        let db = try LibrarySQLite(url: root.appendingPathComponent("Library.sqlite"))
        try db.execute("""
            WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<10000)
            INSERT INTO tracks(id,source_id,path,identity,signature,title,artist,album,album_artist,
                               genre,year,disc,number,duration,added,visible)
            SELECT i,?,i||'.mp3',i,'sig','Song '||i,'Artist','Album','',
                   'Rock',2020,1,i%10,180,i,1 FROM seq
            """, [.text(source.id)])
        let vector = [Float](repeating: 0.025, count: 1280)
        try db.execute("""
            INSERT INTO embeddings(track_id,version,stamp,vector)
            SELECT id,?,identity||':sig',? FROM tracks
            """, [.text(Discogs.version), .blob(vector.withUnsafeBytes { Data($0) })])
        let state = try await library.snapshot()
        let catalog = Catalog(state.tracks)
        let ranker = library.makeRanker()
        func peak() -> Double {
            var usage = rusage()
            XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
            return Double(usage.ru_maxrss) / 1_000_000
        }
        let before = peak()
        let home = try await library.recommendationVectors()
        let first = peak()
        _ = try await ranker.ranked(.radio("1"), limit: 24,
                                    catalog: catalog, sources: state.sources, history: [], recent: [], discover: false)
        XCTAssertEqual(home.count, 10_000)
        let both = peak()
        var times = [Double]()
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            let values = try await library.recommendationVectors()
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            XCTAssertEqual(values.count, 10_000)
        }
        withExtendedLifetime(ranker) {
            print("BENCH peak MB before", before, "home", first, "both", both, "final", peak(),
                  "repeat ms", times.sorted()[2])
        }
        try await library.removeSource(source.id)
        let removed = try await library.recommendationVectors()
        XCTAssertTrue(removed.isEmpty)
        _ = try await library.add(folder, automatic: false)
        let restored = try await library.recommendationVectors()
        XCTAssertEqual(restored.count, 10_000)
        XCTAssertEqual(restored["10000"], vector)
    }
}
