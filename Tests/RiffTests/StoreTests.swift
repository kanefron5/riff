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
