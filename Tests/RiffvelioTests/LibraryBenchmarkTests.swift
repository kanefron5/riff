import Foundation
import XCTest
@testable import RiffvelioData
@testable import AppState

final class LibraryBenchmarkTests: XCTestCase {
    // RIFFVELIO_BENCH=1 swift test -c release --filter LibraryBenchmarkTests
    @MainActor
    func testLibraryEdits() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RIFFVELIO_BENCH"] == "1", "Run with RIFFVELIO_BENCH=1")
        for size in [10_000, 20_000] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let library = try Library(directory: root)
            let folder = root.appendingPathComponent("Music")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = try await library.add(folder, automatic: false)
            let db = try LibrarySQLite(url: root.appendingPathComponent("Library.sqlite"))
            try db.execute("""
                WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<?)
                INSERT INTO tracks(id,source_id,path,identity,signature,title,artist,album,album_artist,
                                   genre,year,disc,number,duration,added,visible)
                SELECT i,?,i||'.mp3',i,'sig','Song '||i,'Artist'||(i/100),'Album'||(i/10),'',
                       'Rock',2020,1,i%10,180,i,1 FROM seq
                """, [.integer(Int64(size)), .text(source.id)])
            try db.execute("""
                WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<?)
                INSERT INTO listens(id,track_id,started,seconds,repeated)
                SELECT i,1+i%?,i,120,0 FROM seq
                """, [.integer(Int64(size * 5)), .integer(Int64(size))])
            _ = try await library.createPlaylist("List")
            let store = Store(library: library, systemIntegration: false)
            try await store.reload(index: false)
            let track = try XCTUnwrap(store.catalog.tracks.last)
            let list = try XCTUnwrap(store.catalog.playlists.first)
            XCTAssertEqual(store.listens.count, size * 5)
            for action in ["like", "rename"] {
                var samples = [Double]()
                for i in 0...9 {
                    let start = ProcessInfo.processInfo.systemUptime
                    if action == "like" { store.favorite(track) }
                    else { store.rename(list, to: "List \(i)") }
                    await store.finishWrites()
                    let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
                    if i > 0 { samples.append(ms) }
                    XCTAssertNil(store.alert)
                    if action == "like" { XCTAssertEqual(store.liked(track), i.isMultiple(of: 2)) }
                    else { XCTAssertEqual(store.catalog.playlists.first?.name, "List \(i)") }
                }
                print("BENCH", size, action, "median ms", samples.sorted()[4])
            }
            await store.shutdown()
        }
    }
}
