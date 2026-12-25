import Foundation
import XCTest
@testable import HomeFeature
@testable import AppState
import RiffvelioData
@testable import RiffvelioDomain
import RiffvelioNetwork

private final class RecordingProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var recorded: [URL] = []

    static var requests: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    static func reset() {
        lock.lock()
        recorded = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.recorded.append(url)
        Self.lock.unlock()
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"count":0,"release-groups":[]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class OnlinePrivacyTests: XCTestCase {
    @MainActor
    func testDisabledLyricSearchRejectsOnlineRequest() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "developer.onlineLyricSearch")
        defer {
            if let previous { defaults.set(previous, forKey: "developer.onlineLyricSearch") }
            else { defaults.removeObject(forKey: "developer.onlineLyricSearch") }
            try? FileManager.default.removeItem(at: directory)
        }
        let store = Store(library: try Library(directory: directory), systemIntegration: false)
        store.onlineLyricSearch = false
        do {
            _ = try await store.remoteLyricHits("privacy test")
            XCTFail("Disabled search must reject online requests")
        } catch is CancellationError {
            // The request is rejected before reaching the provider.
        }
    }

    @MainActor
    func testReleaseDiscoveryOnlyRequestsWhenEnabled() async throws {
        RecordingProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingProtocol.self]
        let session = URLSession(configuration: configuration)
        let artist = "Privacy test " + UUID().uuidString
        let track = Track(id: "test", sourceID: "source", path: "test.flac", title: "Test",
                          artist: artist, album: "Album", albumArtist: artist, genre: "",
                          year: 2026, disc: 1, number: 1, duration: 180, artwork: nil,
                          added: Date(), liked: nil)
        let catalog = Catalog([track])
        let feed = ReleaseFeed(provider: NewReleaseProvider(session: session))
        defer {
            feed.stop()
            session.invalidateAndCancel()
            UserDefaults.standard.removeObject(forKey: "newReleases.mb.v3." + NewRelease.normalized(artist))
            RecordingProtocol.reset()
        }

        feed.configure(catalog: catalog, years: 1, loaded: true, enabled: false, demo: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(RecordingProtocol.requests.isEmpty)

        feed.configure(catalog: catalog, years: 1, loaded: true, enabled: true, demo: false)
        for _ in 0..<100 where RecordingProtocol.requests.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(RecordingProtocol.requests.first?.host, "musicbrainz.org")

        feed.configure(catalog: catalog, years: 1, loaded: true, enabled: false, demo: false)
        feed.start(catalog: catalog, years: 1, retry: true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(RecordingProtocol.requests.count, 1)
    }
}
