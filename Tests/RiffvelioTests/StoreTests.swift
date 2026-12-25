import RiffvelioData
@testable import MusicUI
import Observation
import XCTest
@testable import AppState
@testable import RiffvelioDomain

final class StoreTests: XCTestCase {
    @MainActor
    func testPlayerStateUpdatesWithoutPlaybackBar() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Store(library: try Library(directory: directory), systemIntegration: false)
        func track(_ id: String) -> Track {
            Track(id: id, sourceID: "offline", path: id, title: id, artist: "", album: "",
                  albumArtist: "", genre: "", year: 0, disc: 1, number: 1,
                  duration: 180, artwork: nil, added: .distantPast, liked: nil)
        }
        let a = track("a"), b = track("b")
        store.player.play([a, b], at: 0)
        XCTAssertEqual(store.currentID, a.id)
        XCTAssertTrue(store.isPlaying)
        XCTAssertFalse(store.currentFileAvailable)
        store.player.pause()
        XCTAssertFalse(store.isPlaying)
        store.player.play(at: 1)
        XCTAssertEqual(store.currentID, b.id)
        XCTAssertNil(store.lyrics)
        XCTAssertFalse(store.currentFileAvailable)
        await store.shutdown()
    }

    @MainActor
    func testCollectionControlMatchesWholeQueueAndRechecksOnClick() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "player.shuffle")
        defer {
            defaults.set(saved, forKey: "player.shuffle")
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set(false, forKey: "player.shuffle")
        let store = Store(library: try Library(directory: directory), systemIntegration: false)
        func track(_ id: String) -> Track {
            Track(id: id, sourceID: "test", path: id, title: id, artist: "", album: "",
                  albumArtist: "", genre: "", year: 0, disc: 1, number: 1,
                  duration: 180, artwork: nil, added: .distantPast, liked: nil)
        }
        let a = track("a"), b = track("b"), c = track("c")
        let player = store.player
        player.play([a, b], at: 0)
        let control = CollectionPlayControl(store: store, tracks: [a, c])
        XCTAssertFalse(control.playing)
        control.perform()
        XCTAssertEqual(player.queue.map(\.id), ["a", "c"])
        XCTAssertTrue(control.playing)
        let revision = player.queueRevision
        control.perform()
        XCTAssertFalse(player.willResume)
        control.perform()
        XCTAssertTrue(player.willResume)
        XCTAssertEqual(player.queueRevision, revision)

        let changed = expectation(description: "Queue edit invalidates the button without changing the song")
        withObservationTracking {
            XCTAssertTrue(control.playing)
        } onChange: {
            changed.fulfill()
        }
        player.enqueue(b)
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertFalse(control.playing)
        XCTAssertEqual(player.current?.id, a.id)
        control.perform()
        XCTAssertEqual(player.queue.map(\.id), ["a", "c"])
        let filtered = CollectionPlayControl(store: store, tracks: [a])
        filtered.perform()
        XCTAssertEqual(player.queue.map(\.id), ["a"])
        XCTAssertTrue(filtered.playing)
        CollectionPlayControl(store: store, tracks: []).perform()
        XCTAssertTrue(filtered.playing)

        player.play([a, a, b], at: 1)
        player.toggleShuffle()
        let reordered = CollectionPlayControl(store: store, tracks: [b, a, a])
        XCTAssertTrue(reordered.playing)
        XCTAssertFalse(CollectionPlayControl(store: store, tracks: [a, b, b]).playing)
        reordered.perform()
        XCTAssertFalse(player.willResume)
        await store.shutdown()
    }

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
    func testRadioTakesNextSharedAnalysisSlot() {
        var order = AnalysisOrder(library: ["first", "other", "seed"])
        var pending: Set<String> = ["first", "other", "seed"]
        let revision = UUID()
        XCTAssertEqual(order.next(queue: [], revision: revision, index: 0, pending: &pending), "first")
        XCTAssertEqual(order.next(queue: [], revision: revision, index: 0, priority: "seed", pending: &pending), "seed")
        XCTAssertEqual(order.next(queue: [], revision: revision, index: 0, priority: "seed", pending: &pending), "other")
        XCTAssertTrue(pending.isEmpty)
    }

    func testLoudnessFollowsUpcomingQueueBeforeLibrary() {
        let ids = ["other", "current", "next", "later", "inserted"]
        var pending = Set(ids)
        var order = AnalysisOrder(library: ids)
        func track(_ id: String) -> Track {
            Track(id: id, sourceID: "test", path: id, title: id, artist: "", album: "",
                  albumArtist: "", genre: "", year: 0, disc: 1, number: 1,
                  duration: 180, artwork: nil, added: .distantPast, liked: nil)
        }
        var queue = [track("current")] + Array(repeating: track("cached"), count: 26)
        queue += [track("next"), track("later")]
        var revision = UUID()
        func next() -> String? {
            order.next(queue: queue, revision: revision, index: 0, pending: &pending)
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
    func testAnalysisPoolRefillsAndLimitsConcurrency() async throws {
        for thermal in [ProcessInfo.ThermalState.nominal, .serious, .critical] {
            var pending = Array(0..<7)
            var slots = [Int]()
            var completed = [String]()
            try await AnalysisPool.run(thermalState: { thermal }, next: {
                guard let id = pending.popLast() else { return nil }
                return String(id)
            }, measure: { id, _ in
                var result = AudioAnalysisResult()
                result.gain = id == "4" ? nil : 1
                return result
            }, finished: { id, result in
                XCTAssertEqual(result.gain, id == "4" ? nil : 1)
                completed.append(id)
            }, progress: { if $0 > 0 { slots.append($0) } })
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
