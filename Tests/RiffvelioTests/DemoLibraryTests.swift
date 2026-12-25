import Foundation
import XCTest
@testable import AppState
@testable import RiffvelioData
@testable import RiffvelioDomain

final class DemoLibraryTests: XCTestCase {
    func testDemoIsSeparatePersistentAndSilent() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let real = try Library(directory: root)
        let demoDirectory = root.appendingPathComponent("Demo")
        let demo = try Library(directory: demoDirectory)
        try await demo.prepareDemo()
        let initial = try await demo.snapshot(includingHistory: true)
        XCTAssertGreaterThan(initial.tracks.count, 60)
        XCTAssertEqual(initial.playlists.count, 4)
        XCTAssertFalse(initial.listens.isEmpty)
        XCTAssertTrue(initial.sources.first?.online == true)
        let track = try XCTUnwrap(initial.tracks.first)
        let media = demoDirectory.appendingPathComponent("Media").appendingPathComponent(track.path)
        let wav = try Data(contentsOf: media)
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertTrue(wav.dropFirst(44).allSatisfy { $0 == 0 })
        let artwork = demoDirectory.appendingPathComponent("Artwork").appendingPathComponent(try XCTUnwrap(track.artwork))
        XCTAssertTrue(FileManager.default.fileExists(atPath: artwork.path))
        _ = try await demo.like(track.id, false)
        try await demo.prepareDemo()
        let again = try await demo.snapshot(includingHistory: true)
        XCTAssertEqual(initial.tracks.count, again.tracks.count)
        XCTAssertNil(again.tracks.first(where: { $0.id == track.id })?.liked)
        let realState = try await real.snapshot(includingHistory: true)
        XCTAssertTrue(realState.tracks.isEmpty)
        XCTAssertTrue(realState.listens.isEmpty)
    }
    @MainActor
    func testDemoProfileHasDistinctSoundGroups() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try Library(directory: directory)
        try await library.prepareDemo()
        let store = Store(library: library, systemIntegration: false, demo: true)
        await store.start()
        let ids = Set(store.catalog.tracks.map(\.id))
        let vectors = try await store.profileVectors(ids: ids)
        XCTAssertEqual(vectors.count, ids.count)
        XCTAssertGreaterThan(Set(vectors.values.compactMap { $0.firstIndex(of: 1) }).count, 1)
        await store.shutdown()
    }

}
