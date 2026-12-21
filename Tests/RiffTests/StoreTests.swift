import RiffData
import XCTest
@testable import AppState
@testable import RiffDomain

final class StoreTests: XCTestCase {
    @MainActor
    func testPlaylistEditsRefreshCatalogAndNavigation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        store.create("First", with: [])
        await store.finishWrites()
        let playlist = try XCTUnwrap(store.catalog.playlists.first)
        XCTAssertEqual(store.page, .playlist(playlist.id))
        store.rename(playlist, to: "Second")
        store.rename(playlist, to: "Third")
        await store.finishWrites()
        XCTAssertEqual(store.catalog.playlists.first?.name, "Third")
        store.go(.settings)
        store.go(.playlist(playlist.id))
        store.delete(playlist)
        await store.finishWrites()
        XCTAssertTrue(store.catalog.playlists.isEmpty)
        XCTAssertEqual(store.page, .home)
        store.goBack()
        XCTAssertEqual(store.page, .settings)
        store.goBack()
        XCTAssertEqual(store.page, .home)
        XCTAssertNil(store.alert)
        await store.shutdown()
    }
}

extension StoreTests {
    @MainActor
    func testProfileFallsBackToHistoryWithoutRecommendations() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let saved = UserDefaults.standard.object(forKey: "mix.enabled")
        defer {
            UserDefaults.standard.set(saved, forKey: "mix.enabled")
            try? FileManager.default.removeItem(at: directory)
        }
        UserDefaults.standard.set(true, forKey: "mix.enabled")
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        XCTAssertEqual(store.profileDestination, .profile)
        store.go(.profile)
        store.go(.settings)
        store.recommendations = false
        XCTAssertEqual(store.profileDestination, .history)
        store.goBack()
        XCTAssertEqual(store.page, .history)
        store.go(.home)
        store.go(.profile)
        XCTAssertEqual(store.page, .history)
    }
}

extension StoreTests {
    func testLoudnessFollowsUpcomingQueueBeforeLibrary() {
        let ids = ["other", "current", "next", "later", "inserted"]
        var pending = Dictionary(uniqueKeysWithValues: ids.map {
            ($0, LoudnessEntry(id: $0, stamp: "", gain: nil))
        })
        var order = LoudnessOrder(library: ids)
        func track(_ id: String) -> Track {
            Track(id: id, sourceID: "test", path: id, title: id, artist: "", album: "",
                  albumArtist: "", genre: "", year: 0, disc: 1, number: 1,
                  duration: 180, artwork: nil, added: .distantPast, liked: nil)
        }
        var queue = [track("current")] + Array(repeating: track("cached"), count: 26)
        queue += [track("next"), track("later")]
        var revision = UUID()
        func next() -> String? {
            order.next(queue: queue, revision: revision, index: 0, pending: &pending)?.id
        }
        XCTAssertEqual(next(), "next")
        queue.insert(track("inserted"), at: 1)
        revision = UUID()
        XCTAssertEqual(next(), "inserted")
        XCTAssertEqual(next(), "later")
        XCTAssertEqual(next(), "other")
        XCTAssertEqual(next(), "current")
        XCTAssertNil(next())
    }
}

extension StoreTests {
    @MainActor
    func testLoudnessPoolRefillsAndLimitsConcurrency() async throws {
        for thermal in [ProcessInfo.ThermalState.nominal, .serious, .critical] {
            var pending = Array(0..<7)
            var slots = [Int]()
            var completed = [String]()
            try await LoudnessPool.run(thermalState: { thermal }, next: {
                guard let id = pending.popLast() else { return nil }
                let entry = LoudnessEntry(id: String(id), stamp: "", gain: nil)
                return LoudnessPool.Job(entry: entry, url: URL(fileURLWithPath: "/test"), duration: 60)
            }, measure: { job in
                job.entry.id == "4" ? nil : 1
            }, finished: { job, gain, _ in
                XCTAssertEqual(gain, job.entry.id == "4" ? nil : 1)
                completed.append(job.entry.id)
            }, progress: { slots.append($0) })
            XCTAssertEqual(slots, thermal == .nominal ? [3, 3, 3, 3, 3, 2, 1] : Array(repeating: 1, count: 7))
            XCTAssertEqual(completed.sorted(), (0..<7).map(String.init))
        }
    }
}

extension StoreTests {
    func testLoudnessConcurrencyRespondsToSystemPressure() {
        var policy = LoudnessConcurrency()
        func limit(_ busy: Double? = nil, cpus: Int = 14, thermal: ProcessInfo.ThermalState = .nominal,
                   lowPower: Bool = false) -> Int {
            policy.update(cpus: cpus, busy: busy, thermal: thermal, lowPower: lowPower)
        }
        XCTAssertEqual(limit(), 3)
        for expected in 4...10 { XCTAssertEqual(limit(0.35), expected) }
        XCTAssertEqual(limit(0.2), 10)
        XCTAssertEqual(limit(0.8), 10)
        XCTAssertEqual(limit(0.92), 8)
        XCTAssertEqual(limit(thermal: .fair), 5)
        XCTAssertEqual(limit(lowPower: true), 3)
        XCTAssertEqual(limit(thermal: .serious), 1)
        XCTAssertEqual(limit(0.2, cpus: 2), 1)
        XCTAssertEqual(limit(0.2), 2)
    }
}
