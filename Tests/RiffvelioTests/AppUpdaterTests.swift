import Foundation
import XCTest
@testable import SettingsFeature

final class AppUpdaterTests: XCTestCase {
    func testVersionComparison() throws {
        XCTAssertTrue(try UpdateVersion.isNewer("10.0.0", than: "9.9.9"))
        XCTAssertTrue(try UpdateVersion.isNewer("9.10.0", than: "9.9.9"))
        XCTAssertFalse(try UpdateVersion.isNewer("9.0.0", than: "9.0.0"))
        XCTAssertFalse(try UpdateVersion.isNewer("8.9.9", than: "9.0.0"))
        XCTAssertThrowsError(try UpdateVersion.isNewer("9.0.0-beta", than: "9.0.0"))
        XCTAssertNil(UpdateVersion.components("9..0"))
    }

    func testReleaseSelectsMatchingArchive() throws {
        let json = """
        {"tag_name":"v10.0.0","body":"Changes","html_url":"https://github.com/kanefron5/riffvelio/releases/tag/v10.0.0",
         "assets":[{"name":"other.zip","browser_download_url":"https://github.com/other.zip","size":1},
                   {"name":"Riffvelio-v10.0.0-macos-arm64.zip","browser_download_url":"https://github.com/archive.zip","size":12,"digest":"sha256:abc"}]}
        """
        let release = try JSONDecoder().decode(UpdateRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.version, "10.0.0")
        XCTAssertEqual(release.archive?.size, 12)
        XCTAssertEqual(release.body, "Changes")
    }

    func testReleaseNotesUseSelectedLanguage() {
        let body = """
        ## Русский
        ### Исправления
        - Исправлен звук.
        ## English
        ### Fixes
        - Audio fixed.
        ## Français
        - Son corrigé.
        """
        XCTAssertEqual(ReleaseNotesLanguage.text(from: body, language: .ru), "### Исправления\n- Исправлен звук.")
        XCTAssertEqual(ReleaseNotesLanguage.text(from: body, language: .en), "### Fixes\n- Audio fixed.")
    }

    func testReleaseNotesKeepLegacyBodyAndFallbackToEnglish() {
        XCTAssertEqual(ReleaseNotesLanguage.text(from: "## Fixes\n- Audio fixed.", language: .ru),
                       "## Fixes\n- Audio fixed.")
        XCTAssertEqual(ReleaseNotesLanguage.text(from: "## English\n- Audio fixed.", language: .ru),
                       "- Audio fixed.")
        XCTAssertEqual(ReleaseNotesLanguage.text(from: "## Русский\n- Исправлено.", language: .en), "")
    }

    func testArchiveChecksum() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try AppUpdater.sha256(file), "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

private final class DelayedReleaseProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let data = Data("""
        {"tag_name":"v9.0.0","body":"Changes","html_url":"https://github.com/kanefron5/riffvelio/releases","assets":[]}
        """.utf8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

extension AppUpdaterTests {
    @MainActor
    func testRecheckKeepsPreviousResultWhileLoading() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedReleaseProtocol.self]
        let updater = AppUpdater(session: URLSession(configuration: configuration))
        await updater.check(current: "8.9.9")
        let previous = updater.phase
        guard case .available = previous else { return XCTFail("Expected available release") }
        let recheck = Task { await updater.check(current: "8.9.9") }
        await Task.yield()
        XCTAssertEqual(updater.phase, previous)
        await recheck.value
        XCTAssertEqual(updater.phase, previous)
    }
}

extension AppUpdaterTests {
    func testDownloadFraction() {
        XCTAssertEqual(AppUpdater.downloadFraction(received: 25, total: 100), 0.25)
        XCTAssertEqual(AppUpdater.downloadFraction(received: 120, total: 100), 1)
        XCTAssertEqual(AppUpdater.downloadFraction(received: -1, total: 100), 0)
        XCTAssertEqual(AppUpdater.downloadFraction(received: 25, total: 0), 0)
    }
}

extension AppUpdaterTests {
    @MainActor
    func testCheckTimesOut() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedReleaseProtocol.self]
        let updater = AppUpdater(session: URLSession(configuration: configuration), checkTimeout: .milliseconds(10))
        await updater.check(current: "8.9.9")
        XCTAssertEqual(updater.phase, .failed)
    }
}

private final class DownloadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0

    func record(_ value: Int64) { lock.withLock { bytes = max(bytes, value) } }
    var received: Int64 { lock.withLock { bytes } }
}

extension AppUpdaterTests {
    func testLiveReleaseDownload() async throws {
        guard ProcessInfo.processInfo.environment["RIFFVELIO_LIVE_UPDATE_TEST"] == "1" else {
            throw XCTSkip("Set RIFFVELIO_LIVE_UPDATE_TEST=1 to download the published archive.")
        }
        let url = URL(string: "https://github.com/kanefron5/riffvelio/releases/download/v9.0.0/Riff-v9.0.0-macos-arm64.zip")!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let counter = DownloadCounter()
        let download = UpdateDownload { counter.record($0) }
        try await download.save(from: url, to: file, configuration: .ephemeral)
        XCTAssertGreaterThan(counter.received, 0)
        XCTAssertEqual(try AppUpdater.sha256(file),
                       "sha256:217adc1aaae6b356150bd5b33884b3de05847a2ff4c8cfb6c24a0e3816b6890f")
    }
}

extension AppUpdaterTests {
    func testAutomaticUpdatePolicy() {
        let now = Date(timeIntervalSince1970: 100_000)
        XCTAssertTrue(AutomaticUpdatePolicy.shouldCheck(lastAttempt: nil, failed: false, now: now))
        XCTAssertFalse(AutomaticUpdatePolicy.shouldCheck(lastAttempt: now.addingTimeInterval(-60), failed: false, now: now))
        XCTAssertTrue(AutomaticUpdatePolicy.shouldCheck(lastAttempt: now.addingTimeInterval(-21_600), failed: false, now: now))
        XCTAssertFalse(AutomaticUpdatePolicy.shouldCheck(lastAttempt: now.addingTimeInterval(-899), failed: true, now: now))
        XCTAssertTrue(AutomaticUpdatePolicy.shouldCheck(lastAttempt: now.addingTimeInterval(-900), failed: true, now: now))
    }
}

extension AppUpdaterTests {
    func testAutomaticUpdateDecisions() {
        let now = Date(timeIntervalSince1970: 100_000)
        let tomorrow = now.addingTimeInterval(3600).timeIntervalSince1970
        func present(_ version: String, at date: Date) -> Bool {
            AutomaticUpdatePolicy.shouldPresent(version: version, skipped: "9.0.0", deferred: "9.1.0",
                                                 reminder: tomorrow, now: date)
        }
        XCTAssertFalse(present("9.0.0", at: now))
        XCTAssertFalse(present("9.1.0", at: now))
        XCTAssertTrue(present("9.1.0", at: Date(timeIntervalSince1970: tomorrow)))
        XCTAssertTrue(present("10.0.0", at: now))
    }

    func testReminderUsesNextCalendarDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 100_000)
        let next = AutomaticUpdatePolicy.tomorrow(from: now, calendar: calendar)
        XCTAssertEqual(next, calendar.startOfDay(for: now).addingTimeInterval(86_400))
    }
}
