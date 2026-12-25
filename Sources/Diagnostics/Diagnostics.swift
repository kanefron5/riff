import Foundation

// Only these values can enter the journal. Never pass user content or raw errors.
package enum DiagnosticLevel: String, Codable, Sendable {
    case debug, info, warning, error
}

package enum DiagnosticEvent: String, Codable, Sendable {
    case appStarted, appStopping, appFailed
    case playbackLoaded, playbackStarted, playbackPaused, playbackSeeked, playbackAdvanced
    case playbackFailed, playbackWaiting, playbackRecovered, outputChanged
    case playbackStalled, playbackClockResumed, playbackTickDelayed, playbackClockGap, outputOverload
    case playbackLoadSample, playbackLoadContext, playbackSchedulerDelay
    case playbackRenderSample, playbackRenderGap, playbackRenderDiscontinuity, playbackRenderUnavailable, playbackRenderSilence
    case scanStarted, scanFinished, scanFailed, sourceUnavailable
    case analysisStarted, analysisFinished, analysisFailed, analysisCancelled
    case databaseFailed, databaseOpened, databaseMigrated, libraryEditFailed
    case playlistChanged, playlistFailed, favoritesChanged, historyChanged
    case recommendationRequested, recommendationFailed, recommendationReady
    case searchStarted, searchFinished, searchFailed
    case networkStarted, networkFinished, networkFailed
    case lyricsLoaded, lyricsFailed, releasesLoaded, releasesFailed
    case navigationChanged, settingsChanged, updateFailed, updateChecked
    case exportCompleted, exportFailed, logClearFailed
    case operationStarted, stageCompleted, operationFailed, operationCancelled
}

package enum DiagnosticMetric: String, Codable, Sendable {
    case count, durationMS, code, bytes, remaining, enabled, cached, automatic, success, attempt, service
    case systemCPUPercent, processCPUPercent, loadMilli, schedulerDelayMS
    case peakSystemCPUPercent, peakProcessCPUPercent, sampleAgeMS
    case bufferCount, frameCount, silentFrames, renderGapMS, discontinuityFrames
}

package enum DiagnosticRoute: String, Codable, Sendable {
    case home, tracks, artists, albums, playlists, favorites, replays, history, profile, settings, search, releaseNews
    case artist, album, playlist, developerSettings
}

package enum DiagnosticService: Int, Sendable {
    case lyrics = 1, lyricSearch, releases, artwork, updates
}

package enum DiagnosticFailure: String, Codable, Sendable {
    case cancelled, unavailable, permission, timeout, network, storage, decoding, database, unknown
    case http, invalidResponse, missingField, typeMismatch, missingValue, corrupted, audio

    package static func classify(_ error: Error) -> Self {
        if error is CancellationError { return .cancelled }
        if let classified = error as? any DiagnosticClassifiedError { return classified.diagnosticFailure }
        if let decoding = error as? DecodingError {
            switch decoding {
            case .keyNotFound: return .missingField
            case .typeMismatch: return .typeMismatch
            case .valueNotFound: return .missingValue
            case .dataCorrupted: return .corrupted
            @unknown default: return .decoding
            }
        }
        let ns = error as NSError
        if ns.domain == NSOSStatusErrorDomain || ns.domain == "AVFoundationErrorDomain" { return .audio }
        if ns.domain == NSPOSIXErrorDomain {
            switch ns.code {
            case 1, 13: return .permission
            case 2, 6, 19: return .unavailable
            case 60: return .timeout
            default: return .storage
            }
        }
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorCancelled: return .cancelled
            case NSURLErrorTimedOut: return .timeout
            case NSURLErrorBadServerResponse, NSURLErrorCannotDecodeContentData: return .invalidResponse
            default: return .network
            }
        }
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError: return .permission
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return .unavailable
            default: return .storage
            }
        }
        return .unknown
    }
}

package protocol DiagnosticClassifiedError: Error {
    var diagnosticFailure: DiagnosticFailure { get }
}

package struct DiagnosticRecord: Codable, Sendable {
    package let time: Double
    package let level: DiagnosticLevel
    package let event: DiagnosticEvent
    package let failure: DiagnosticFailure?
    package let metrics: [DiagnosticMetric: Int]
    package let operation: DiagnosticOperation?
    package let stage: DiagnosticStage?
    package let trace: UUID?
    package let parent: UUID?
    package let outcome: DiagnosticOutcome?
    package let environment: DiagnosticEnvironment?
    package let fromRoute: DiagnosticRoute?
    package let toRoute: DiagnosticRoute?

    private enum CodingKeys: String, CodingKey { case time, level, event, failure, metrics, operation, stage, trace, parent, outcome, environment, fromRoute, toRoute }

    package init(time: Double, level: DiagnosticLevel, event: DiagnosticEvent,
                 failure: DiagnosticFailure?, metrics: [DiagnosticMetric: Int],
                 operation: DiagnosticOperation? = nil, stage: DiagnosticStage? = nil, trace: UUID? = nil,
                 parent: UUID? = nil, outcome: DiagnosticOutcome? = nil, environment: DiagnosticEnvironment? = nil,
                 fromRoute: DiagnosticRoute? = nil, toRoute: DiagnosticRoute? = nil) {
        self.time = time
        self.level = level
        self.event = event
        self.failure = failure
        self.metrics = metrics
        self.operation = operation
        self.stage = stage
        self.trace = trace
        self.parent = parent
        self.outcome = outcome
        self.environment = environment
        self.fromRoute = fromRoute
        self.toRoute = toRoute
    }

    package init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        time = try container.decode(Double.self, forKey: .time)
        level = try container.decode(DiagnosticLevel.self, forKey: .level)
        event = try container.decode(DiagnosticEvent.self, forKey: .event)
        failure = try container.decodeIfPresent(DiagnosticFailure.self, forKey: .failure)
        operation = try container.decodeIfPresent(DiagnosticOperation.self, forKey: .operation)
        stage = try container.decodeIfPresent(DiagnosticStage.self, forKey: .stage)
        trace = try container.decodeIfPresent(UUID.self, forKey: .trace)
        parent = try container.decodeIfPresent(UUID.self, forKey: .parent)
        outcome = try container.decodeIfPresent(DiagnosticOutcome.self, forKey: .outcome)
        environment = try container.decodeIfPresent(DiagnosticEnvironment.self, forKey: .environment)
        fromRoute = try container.decodeIfPresent(DiagnosticRoute.self, forKey: .fromRoute)
        toRoute = try container.decodeIfPresent(DiagnosticRoute.self, forKey: .toRoute)
        let values = try container.decode([String: Int].self, forKey: .metrics)
        metrics = Dictionary(uniqueKeysWithValues: values.compactMap { key, value in
            DiagnosticMetric(rawValue: key).map { ($0, value) }
        })
    }

    package func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(time, forKey: .time)
        try container.encode(level, forKey: .level)
        try container.encode(event, forKey: .event)
        try container.encodeIfPresent(failure, forKey: .failure)
        try container.encodeIfPresent(operation, forKey: .operation)
        try container.encodeIfPresent(stage, forKey: .stage)
        try container.encodeIfPresent(trace, forKey: .trace)
        try container.encodeIfPresent(parent, forKey: .parent)
        try container.encodeIfPresent(outcome, forKey: .outcome)
        try container.encodeIfPresent(environment, forKey: .environment)
        try container.encodeIfPresent(fromRoute, forKey: .fromRoute)
        try container.encodeIfPresent(toRoute, forKey: .toRoute)
        try container.encode(Dictionary(uniqueKeysWithValues: metrics.map { ($0.key.rawValue, $0.value) }), forKey: .metrics)
    }
}

package struct DiagnosticSummary: Sendable {
    package let firstEvent: Date?
    package let count: Int
    package let bytes: Int
}

/// A bounded local journal. A future analytics adapter may consume these sanitized records.
package final class Diagnostics: @unchecked Sendable {
    package static let shared: Diagnostics = {
        let environment = ProcessInfo.processInfo.environment
        if environment["RIFFVELIO_TEST_DATA"] != nil || ProcessInfo.processInfo.processName.contains("xctest") ||
            Bundle.main.bundlePath.contains(".xctest") {
            return Diagnostics(directory: nil)
        }
        return Diagnostics()
    }()
    package static let verboseKey = "diagnostics.verbose"
    private let queue = DispatchQueue(label: "dev.riffvelio.diagnostics")
    private let delivery = DispatchQueue(label: "dev.riffvelio.diagnostics.delivery")
    private let file: URL?
    private let clock: @Sendable () -> Date
    private let ttl: TimeInterval
    private let maxBytes: Int
    private var records: [DiagnosticRecord] = []
    private var bytes = 0
    private var lastPrune = Date.distantPast
    private var timer: DispatchSourceTimer?
    private var sink: (@Sendable (DiagnosticRecord) -> Void)?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    package init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Riffvelio/Diagnostics", isDirectory: true),
        ttl: TimeInterval = 3600, maxBytes: Int = 2_000_000,
        clock: @escaping @Sendable () -> Date = { Date() }) {
        self.file = directory?.appendingPathComponent("events.jsonl")
        self.ttl = ttl
        self.maxBytes = max(1024, maxBytes)
        self.clock = clock
        queue.sync {
            if let file {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                         attributes: [.posixPermissions: 0o700])
                if let data = try? Data(contentsOf: file) {
                    records = data.suffix(self.maxBytes).split(separator: 10).compactMap {
                        try? decoder.decode(DiagnosticRecord.self, from: Data($0))
                    }
                }
            }
            prune(rewrite: true)
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60)
        timer.setEventHandler { [weak self] in self?.prune(rewrite: true) }
        timer.resume()
        self.timer = timer
    }

    deinit { timer?.cancel() }

    package func setSink(_ sink: (@Sendable (DiagnosticRecord) -> Void)?) {
        queue.sync { self.sink = sink }
    }

    package func request(_ request: URLRequest, session: URLSession = .shared,
                         service: DiagnosticService, trace: DiagnosticTrace? = nil) async throws -> (Data, URLResponse) {
        let trace = trace ?? begin(service.operation)
        let start = ProcessInfo.processInfo.systemUptime
        let metrics: [DiagnosticMetric: Int] = [.service: service.rawValue]
        log(.debug, .networkStarted, metrics: metrics, trace: trace, stage: .request)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            log(status == 0 || (status >= 400 && status != 404) ? .warning : status == 404 ? .info : .debug, .networkFinished,
                failure: status == 0 ? .invalidResponse : status >= 400 && status != 404 ? .http : nil,
                metrics: [.service: service.rawValue, .code: status, .bytes: data.count, .durationMS: elapsed],
                trace: trace, stage: .response, outcome: status == 404 ? .empty : nil)
            return (data, response)
        } catch {
            let failure = DiagnosticFailure.classify(error)
            log(failure == .cancelled ? .debug : .warning, .networkFailed,
                failure: failure, metrics: metrics.merging(Self.safeCode(error)) { _, new in new },
                trace: trace, stage: .request)
            throw error
        }
    }

    package func log(_ level: DiagnosticLevel, _ event: DiagnosticEvent,
                     failure: DiagnosticFailure? = nil, metrics: [DiagnosticMetric: Int] = [:],
                     trace: DiagnosticTrace? = nil, stage: DiagnosticStage? = nil, outcome: DiagnosticOutcome? = nil,
                     environment: DiagnosticEnvironment? = nil,
                     fromRoute: DiagnosticRoute? = nil, toRoute: DiagnosticRoute? = nil) {
        if level == .debug && !UserDefaults.standard.bool(forKey: Self.verboseKey) { return }
        let record = DiagnosticRecord(time: clock().timeIntervalSince1970, level: level,
                                      event: event, failure: failure, metrics: metrics,
                                      operation: trace?.operation, stage: stage, trace: trace?.id,
                                      parent: trace?.parent, outcome: outcome, environment: environment,
                                      fromRoute: fromRoute, toRoute: toRoute)
        queue.async { [self] in
            if clock().timeIntervalSince(lastPrune) >= 60 { prune(rewrite: true) }
            guard var line = try? encoder.encode(record) else { return }
            line.append(10)
            guard line.count <= maxBytes else { return }
            records.append(record)
            bytes += line.count
            if bytes > maxBytes {
                prune(rewrite: true)
            } else if let file, let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                do { try handle.seekToEnd(); try handle.write(contentsOf: line) } catch { }
            }
            if let sink { delivery.async { sink(record) } }
        }
    }

    package static func safeCode(_ error: Error) -> [DiagnosticMetric: Int] {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain, (-1206 ... -1).contains(ns.code) { return [.code: ns.code] }
        if [NSOSStatusErrorDomain, "AVFoundationErrorDomain", NSPOSIXErrorDomain].contains(ns.domain),
           Int32(exactly: ns.code) != nil { return [.code: ns.code] }
        return [:]
    }

    package func begin(_ operation: DiagnosticOperation) -> DiagnosticTrace {
        let trace = DiagnosticTrace(operation: operation, parent: DiagnosticContext.current?.id)
        log(.debug, .operationStarted, trace: trace)
        return trace
    }

    private func prune(rewrite: Bool) {
        let now = clock().timeIntervalSince1970
        records.removeAll { $0.time < now - ttl || $0.time > now + 60 }
        var lines = records.compactMap { try? encoder.encode($0) }
        bytes = lines.reduce(0) { $0 + $1.count + 1 }
        let target = bytes > maxBytes ? maxBytes * 3 / 4 : maxBytes
        while bytes > target, !lines.isEmpty {
            bytes -= lines.removeFirst().count + 1
            records.removeFirst()
        }
        lastPrune = clock()
        if rewrite, let file {
            var data = Data()
            for line in lines { data.append(line); data.append(10) }
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    /// Flushes pending events and returns the last hour as newline-delimited JSON.
    package func export() -> Data {
        queue.sync {
            prune(rewrite: true)
            var data = Data()
            for record in records {
                if let line = try? encoder.encode(record) { data.append(line); data.append(10) }
            }
            return data
        }
    }

    package func flush() {
        queue.sync { prune(rewrite: true) }
    }

    package func summary() -> DiagnosticSummary {
        queue.sync {
            prune(rewrite: true)
            return DiagnosticSummary(firstEvent: records.map(\.time).min().map(Date.init(timeIntervalSince1970:)),
                                     count: records.count, bytes: bytes)
        }
    }

    package func clear() throws {
        try queue.sync {
            if let file {
                try Data().write(to: file, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            records.removeAll()
            bytes = 0
            lastPrune = clock()
        }
    }
}
