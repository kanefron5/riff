import Foundation
import XCTest
@testable import AppState
@testable import HistoryFeature
@testable import ProfileFeature
import RiffvelioDomain

final class ListeningReportTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    private func fixture(count: Int, tracks: Int) -> (Catalog, [Listen]) {
        let catalog = Catalog((0..<tracks).map { i in
            Track(id: String(i), sourceID: "s", path: String(i), title: "Song", artist: "Artist \(i)",
                  album: "Album", albumArtist: "Band", genre: "Jazz; Genre \(i)", year: 2020, disc: 1,
                  number: i, duration: 300, artwork: nil, added: now, liked: nil)
        })
        let events = (0..<count).map { i in
            Listen(id: String(i), trackID: String(i % tracks), started: now.addingTimeInterval(-Double(i * 180)),
                   seconds: Double(10 + i % 60), repeated: i.isMultiple(of: 3))
        }
        return (catalog, events)
    }

    func testProgressMatchesFullCalculationAndPromotesNewLeader() throws {
        let (catalog, initial) = fixture(count: 12, tracks: 12)
        var events = initial
        let history = HistoryViewModel(history: events, catalog: catalog, days: 7, now: now, calendar: .current)
        let profile = MusicProfile(history: events, catalog: catalog, days: 7, now: now)
        profile.setSoundGroups([.init(seconds: 21, ids: ["0", "1"])])
        for i in [0, 0, 2, 1] {
            let old = events[i]
            events[i].seconds += 30
            let progress = try XCTUnwrap(ListeningProgress(previous: UUID(), old: old, event: events[i],
                                                          newer: i == 0 ? nil : events[i - 1].started))
            history.apply(progress, catalog: catalog, calendar: .current)
            profile.apply(progress, catalog: catalog, calendar: .current)
            let full = MusicProfile(history: events, catalog: catalog, days: 7, now: now)
            XCTAssertEqual(profile.total, full.total)
            XCTAssertEqual(profile.hours, full.hours)
            XCTAssertEqual(profile.tagged, full.tagged)
            XCTAssertEqual(profile.genres, full.genres)
            XCTAssertEqual(profile.artists, full.artists)
            XCTAssertEqual(profile.periods, full.periods)
            XCTAssertEqual(profile.tracks, full.tracks)
            XCTAssertEqual(profile.listeningTime, full.listeningTime)
            XCTAssertEqual(profile.soundSeconds, [events[0].seconds + events[1].seconds])
            let stats = HistoryStats(events)
            XCTAssertEqual(history.stats.totalSeconds, stats.totalSeconds)
            XCTAssertEqual(history.stats.days, stats.days)
            XCTAssertEqual(history.stats.topIDs, stats.topIDs)
            XCTAssertEqual(history.stats.perTrack[old.trackID]?.seconds, stats.perTrack[old.trackID]?.seconds)
            XCTAssertEqual(history.changedRow, i + 1)
            guard case .event(let row) = history.rows[i + 1] else { return XCTFail("Missing event") }
            XCTAssertEqual(row.seconds, events[i].seconds)
        }
    }

    func testProgressRequiresRebuildAtSessionBoundary() {
        let old = Listen(id: "old", trackID: "a", started: now, seconds: 60, repeated: false)
        var updated = old
        updated.seconds = 61
        XCTAssertNil(ListeningProgress(previous: UUID(), old: old, event: updated, newer: now.addingTimeInterval(7260)))
        XCTAssertNotNil(ListeningProgress(previous: UUID(), old: old, event: updated, newer: now.addingTimeInterval(7259)))
    }

    // RIFFVELIO_BENCH=1 swift test -c release --filter ListeningReportTests
    func testCheckpointBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RIFFVELIO_BENCH"] == "1", "Run with RIFFVELIO_BENCH=1")
        let (catalog, events) = fixture(count: 50_000, tracks: 10_000)
        func measureReport<T: ListeningReport>(_ type: T.Type) throws {
            var full = [Double](), updates = [Double]()
            for _ in 0..<7 {
                let start = ProcessInfo.processInfo.systemUptime
                let report = T(history: events, catalog: catalog, days: 0, now: now, calendar: .current)
                full.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
                var event = events[0]
                for _ in 0..<100 {
                    let old = event
                    event.seconds += 5
                    let change = try XCTUnwrap(ListeningProgress(previous: UUID(), old: old, event: event, newer: nil))
                    let tick = ProcessInfo.processInfo.systemUptime
                    report.apply(change, catalog: catalog, calendar: .current)
                    updates.append((ProcessInfo.processInfo.systemUptime - tick) * 1000)
                }
            }
            print("BENCH", type, "median ms full", full.sorted()[3], "progress", updates.sorted()[350])
        }
        try measureReport(HistoryViewModel.self)
        try measureReport(MusicProfile.self)
    }
}
