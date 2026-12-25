import Foundation

package enum DiagnosticOperation: String, Codable, Sendable {
    case lyrics, lyricSearch, releases, artwork, updates
    case playback, scan, analysis, recommendations, database, playlist, history, search, library
}

extension DiagnosticService {
    var operation: DiagnosticOperation {
        switch self {
        case .lyrics: return .lyrics
        case .lyricSearch: return .lyricSearch
        case .releases: return .releases
        case .artwork: return .artwork
        case .updates: return .updates
        }
    }
}

package enum DiagnosticStage: String, Codable, Sendable {
    case request, response, decode, cacheRead, cacheWrite, read, write, prepare, open
    case schedule, play, render, enumerate, analyze, rank, validate, commit, restore, export
    case bind, step, rollback, install
}

package enum DiagnosticOutcome: String, Codable, Sendable {
    case hit, miss, disabled, stale, offline, empty, retry, fallback, skipped, complete
}

enum DiagnosticContext {
    @TaskLocal static var current: DiagnosticTrace? = nil
}

/// A random, short-lived correlation value. It is never derived from user content.
package struct DiagnosticTrace: Sendable {
    package let operation: DiagnosticOperation
    package let id = UUID()
    package let parent: UUID?

    package func note(_ stage: DiagnosticStage, outcome: DiagnosticOutcome? = nil, metrics: [DiagnosticMetric: Int] = [:]) {
        let important = outcome == .fallback || outcome == .offline || outcome == .stale || outcome == .retry
        Diagnostics.shared.log(important ? .info : .debug, .stageCompleted, metrics: metrics, trace: self, stage: stage, outcome: outcome)
    }

    package func failed(_ stage: DiagnosticStage, error: Error, metrics: [DiagnosticMetric: Int] = [:]) {
        let failure = DiagnosticFailure.classify(error)
        let values = metrics.merging(Diagnostics.safeCode(error)) { first, _ in first }
        failed(stage, failure: failure, metrics: values)
    }

    package func failed(_ stage: DiagnosticStage, failure: DiagnosticFailure, metrics: [DiagnosticMetric: Int] = [:]) {
        Diagnostics.shared.log(failure == .cancelled ? .debug : .warning,
                               failure == .cancelled ? .operationCancelled : .operationFailed,
                               failure: failure, metrics: metrics, trace: self, stage: stage)
    }

    package func run<T>(_ stage: DiagnosticStage, _ body: () throws -> T) rethrows -> T {
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let result = try DiagnosticContext.$current.withValue(self) { try body() }
            note(stage, metrics: [.durationMS: Int((ProcessInfo.processInfo.systemUptime - start) * 1000)])
            return result
        } catch {
            failed(stage, error: error)
            throw error
        }
    }

    package func run<T>(_ stage: DiagnosticStage, _ body: () async throws -> T) async rethrows -> T {
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let result = try await DiagnosticContext.$current.withValue(self) { try await body() }
            note(stage, metrics: [.durationMS: Int((ProcessInfo.processInfo.systemUptime - start) * 1000)])
            return result
        } catch {
            failed(stage, error: error)
            throw error
        }
    }
}
