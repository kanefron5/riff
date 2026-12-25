import Foundation
import RiffvelioDiagnostics
import RiffvelioDomain
@testable import AppState
@testable import RiffvelioPlayback
import XCTest

private final class DiagnosticHTTPStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("private-response-body".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class DiagnosticClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    func now() -> Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
}

final class DiagnosticsTests: XCTestCase {
    func testRenderProbeReportsBufferGapsAndDiscontinuities() throws {
        let journal = Diagnostics(directory: nil)
        let reported = expectation(description: "render discontinuity")
        journal.setSink { record in
            if record.event == .playbackRenderDiscontinuity { reported.fulfill() }
        }
        let probe = AudioRenderProbe(journal: journal)
        probe.start(trace: nil)
        probe.record(frameCount: 100, sampleRate: 10_000, sampleTime: 0, silent: true)
        Thread.sleep(forTimeInterval: 0.08)
        probe.record(frameCount: 100, sampleRate: 10_000, sampleTime: 1000, silent: false)
        wait(for: [reported], timeout: 5)
        journal.setSink(nil)
        probe.stop()
        let records = try journal.export().split(separator: 10).map {
            try JSONDecoder().decode(DiagnosticRecord.self, from: Data($0))
        }
        let gap = try XCTUnwrap(records.first { $0.event == .playbackRenderGap })
        XCTAssertGreaterThanOrEqual(gap.metrics[.renderGapMS] ?? 0, 50)
        XCTAssertEqual(gap.metrics[.discontinuityFrames], 900)
        XCTAssertEqual(gap.metrics[.silentFrames], 100)
        XCTAssertEqual(gap.metrics[.frameCount], 200)
    }

    func testPlaybackLoadMonitorReportsSamplesAndContext() throws {
        let journal = Diagnostics(directory: nil)
        let first = expectation(description: "load sample")
        let context = expectation(description: "load context")
        journal.setSink { record in
            if record.event == .playbackLoadSample { first.fulfill() }
            if record.event == .playbackLoadContext { context.fulfill() }
        }
        let monitor = PlaybackLoadMonitor(journal: journal)
        monitor.start(trace: nil)
        wait(for: [first], timeout: 6)
        monitor.mark()
        wait(for: [context], timeout: 3)
        journal.setSink(nil)
        monitor.stop()
        let records = try journal.export().split(separator: 10).map {
            try JSONDecoder().decode(DiagnosticRecord.self, from: Data($0))
        }
        let sample = try XCTUnwrap(records.first { $0.event == .playbackLoadContext })
        XCTAssertNotNil(sample.metrics[.sampleAgeMS])
        if let cpu = sample.metrics[.systemCPUPercent] { XCTAssertTrue((0...100).contains(cpu)) }
    }

    func testNavigationRecordsOnlyRouteCategories() throws {
        let journal = Diagnostics(directory: nil)
        let previous = Page.artist("Private artist").diagnosticRoute
        let next = Page.playlist("private-playlist-id").diagnosticRoute
        journal.log(.info, .navigationChanged, fromRoute: previous, toRoute: next)
        let data = journal.export()
        let record = try JSONDecoder().decode(DiagnosticRecord.self, from: data)
        XCTAssertEqual(record.fromRoute, .artist)
        XCTAssertEqual(record.toRoute, .playlist)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("Private artist"))
        XCTAssertFalse(json.contains("private-playlist-id"))
        XCTAssertEqual(Page.album("private-album").diagnosticRoute, .album)
    }

    func testSummaryAndClearPersistToDisk() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = DiagnosticClock()
        let journal = Diagnostics(directory: directory, clock: { clock.now() })
        journal.log(.info, .appStarted)
        clock.advance(10)
        journal.log(.warning, .playbackFailed)
        let summary = journal.summary()
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary.firstEvent?.timeIntervalSince1970, 1_800_000_000)
        XCTAssertEqual(summary.bytes, journal.export().count)
        try journal.clear()
        XCTAssertEqual(journal.summary().count, 0)
        XCTAssertNil(journal.summary().firstEvent)
        let reopened = Diagnostics(directory: directory, clock: { clock.now() })
        XCTAssertTrue(reopened.export().isEmpty)
    }

    func testFailedClearPreservesInMemoryEvents() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let journal = Diagnostics(directory: file)
        journal.log(.info, .appStarted)
        XCTAssertThrowsError(try journal.clear())
        XCTAssertEqual(journal.summary().count, 1)
    }

    func testEnvironmentContainsOnlySafeHardwareNames() throws {
        XCTAssertEqual(DiagnosticEnvironment.modelName("MacBookPro18,3"), "MacBookPro18,3")
        XCTAssertNil(DiagnosticEnvironment.modelName("Roman's MacBookPro18,3"))
        XCTAssertNil(DiagnosticEnvironment.modelName("Mac15,3\n"))
        XCTAssertEqual(DiagnosticEnvironment.processorName("Apple M4 Pro"), "Apple M4 Pro")
        XCTAssertNil(DiagnosticEnvironment.processorName("private machine name"))
        XCTAssertEqual(DiagnosticEnvironment.processorName("Intel secret-user i7-1234"), "Intel Core i7")

        let environment = DiagnosticEnvironment.current()
        XCTAssertGreaterThan(environment.logicalCores, 0)
        XCTAssertGreaterThan(environment.memoryGiB, 0)
        let journal = Diagnostics(directory: nil)
        journal.log(.info, .appStarted, environment: environment)
        let record = try JSONDecoder().decode(DiagnosticRecord.self, from: journal.export())
        XCTAssertEqual(record.environment?.macOS, environment.macOS)
        XCTAssertEqual(record.environment?.architecture, environment.architecture)
    }

    func testNestedOperationsShareOnlyEphemeralCorrelation() async throws {
        let parent = Diagnostics.shared.begin(.lyrics)
        let child = await parent.run(.request) {
            await Task.yield()
            return Diagnostics.shared.begin(.lyrics)
        }
        XCTAssertEqual(child.parent, parent.id)
        XCTAssertNotEqual(child.id, parent.id)
        XCTAssertNil(Diagnostics.shared.begin(.search).parent)
    }

    func testTraceRecordsHTTPAndDecodingFailureWithoutContent() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiagnosticHTTPStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let trace = Diagnostics.shared.begin(.lyrics)
        let url = URL(string: "https://private.example/secret-query")!
        let (data, _) = try await Diagnostics.shared.request(URLRequest(url: url), session: session, service: .lyrics, trace: trace)
        XCTAssertThrowsError(try trace.run(.decode) { try JSONDecoder().decode([String: String].self, from: data) })
        let exported = Diagnostics.shared.export()
        let records = try exported.split(separator: 10).map { try JSONDecoder().decode(DiagnosticRecord.self, from: Data($0)) }
            .filter { $0.trace == trace.id }
        XCTAssertTrue(records.contains { $0.stage == .response && $0.failure == .http && $0.metrics[.code] == 503 })
        XCTAssertTrue(records.contains { $0.stage == .decode && $0.failure == .corrupted })
        let text = String(decoding: exported, as: UTF8.self)
        XCTAssertFalse(text.contains("secret-query"))
        XCTAssertFalse(text.contains("private-response-body"))
    }

    func testPlaybackClockDetectsLagAndResetsAfterSeekOrSleep() {
        var probe = PlaybackClockProbe(position: 0, uptime: 10)
        XCTAssertNil(probe.sample(position: 0.5, uptime: 10.5))
        XCTAssertEqual(probe.sample(position: 0.7, uptime: 11), 300)
        XCTAssertNil(probe.sample(position: 25, uptime: 11.25))
        XCTAssertNil(probe.sample(position: 25.2, uptime: 30))
        XCTAssertNil(probe.sample(position: 26.2, uptime: 31))
    }

    func testJournalExpiresAndSurvivesRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = DiagnosticClock()
        let journal = Diagnostics(directory: directory, clock: { clock.now() })
        journal.log(.info, .playbackStarted)
        XCTAssertFalse(journal.export().isEmpty)
        let reopened = Diagnostics(directory: directory, clock: { clock.now() })
        XCTAssertFalse(reopened.export().isEmpty)
        clock.advance(3601)
        XCTAssertTrue(reopened.export().isEmpty)
        XCTAssertTrue(try Data(contentsOf: directory.appendingPathComponent("events.jsonl")).isEmpty)
    }

    func testJournalBoundsSizeAndDoesNotIncludeErrorContent() throws {
        let journal = Diagnostics(directory: nil, maxBytes: 1024)
        let secret = "private-user-path-token"
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError,
                            userInfo: [NSLocalizedDescriptionKey: secret])
        for _ in 0..<100 {
            journal.log(.warning, .playbackFailed, failure: .classify(error))
        }
        let data = journal.export()
        XCTAssertLessThanOrEqual(data.count, 1024)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains(secret))
        XCTAssertTrue(text.contains("permission"))
        for line in data.split(separator: 10) {
            _ = try JSONDecoder().decode(DiagnosticRecord.self, from: Data(line))
        }
    }

    func testClassifiesNetworkWithoutRecordingURL() {
        let error = URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://private.example/token")!])
        XCTAssertEqual(DiagnosticFailure.classify(error), .timeout)
    }
}
