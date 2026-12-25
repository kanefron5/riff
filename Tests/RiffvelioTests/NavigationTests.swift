import AppState
import Foundation
import RiffvelioData
import RiffvelioDomain
import XCTest

final class NavigationTests: XCTestCase {
    @MainActor
    func testReleaseNewsRemainsInHistoryAcrossSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        let home = store.navigation
        store.go(.releaseNews)
        let releases = store.navigation
        store.go(.settings)
        store.goBack()
        XCTAssertTrue(store.navigation === releases)
        store.goBack()
        XCTAssertTrue(store.navigation === home)
        store.goForward()
        XCTAssertTrue(store.navigation === releases)
    }

    @MainActor
    func testHistoryKeepsIndependentEntriesAndRestoresSearch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        let home = store.navigation
        home.horizontalOffsets["recent"] = 320
        home.horizontalOffsets["artists"] = 160
        store.go(.tracks)
        XCTAssertTrue(store.navigation.horizontalOffsets.isEmpty)
        store.goBack()
        XCTAssertEqual(store.navigation.horizontalOffsets, ["recent": 320, "artists": 160])
        store.go(.tracks)
        let first = store.navigation
        first.filter = "Jazz"
        first.genre = "Jazz"
        first.sort = .title
        first.scroll.offset = 420
        store.query = "Miles"
        store.go(.search)
        store.go(.album("album"))
        store.go(.tracks)
        let second = store.navigation
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(second.filter, "")
        store.goBack()
        store.goBack()
        XCTAssertEqual(store.page, .search)
        XCTAssertEqual(store.query, "Miles")
        store.goBack()
        XCTAssertEqual(store.navigation.id, first.id)
        XCTAssertEqual(store.navigation.filter, "Jazz")
        XCTAssertEqual(store.navigation.genre, "Jazz")
        XCTAssertEqual(store.navigation.sort, .title)
        XCTAssertEqual(store.navigation.scroll.offset, 420)
        store.goForward()
        XCTAssertEqual(store.page, .search)
        store.goForward()
        store.goForward()
        XCTAssertEqual(store.navigation.id, second.id)
        store.goBack()
        store.go(.settings)
        XCTAssertTrue(store.forward.isEmpty)
    }

    func testScrollFollowsTrackOrNearestRemainingRow() {
        var scroll = NavigationScroll()
        scroll.offset = 300
        scroll.row = 3
        scroll.trackID = "d"
        XCTAssertEqual(scroll.restoredOffset(ids: ["a", "d", "b", "c"]), 188)
        XCTAssertEqual(scroll.restoredOffset(ids: ["a", "b"]), 188)
        scroll.neighbors = [.init(id: "e", distance: 1), .init(id: "c", distance: -1)]
        XCTAssertEqual(scroll.restoredOffset(ids: ["e", "a", "c"]), 76)
        XCTAssertEqual(scroll.restoredOffset(ids: []), 0)
    }
}
