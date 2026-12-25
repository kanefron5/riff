import RiffvelioDiagnostics
import RiffvelioLocalization
import Foundation
import RiffvelioDomain

extension Store {
    func finishRecommendationAnalysis(_ id: String) {
        pendingAnalysisIDs.remove(id)
        if id == analyzingRadioID { radioWait?.signal.continuation.finish() }
    }

    func runAnalysis(priorityID: String?) async {
        Diagnostics.shared.log(.info, .analysisStarted)
        let rank = recommendations && !paused
        let levels = normalization
        // New vectors are immediately available to playback. Batch home updates
        // while indexing a folder so each song does not restart album ranking.
        var publishedAt: Double?
        var unpublished = false
        defer {
            Diagnostics.shared.log(Task.isCancelled ? .debug : .info, Task.isCancelled ? .analysisCancelled : .analysisFinished)
            if unpublished { audioRevision += 1 }
            if !Task.isCancelled {
                pendingAnalysisIDs.removeAll()
                progress.running = false
                radioWait?.signal.continuation.finish()
            }
        }
        do {
            if recommendations && paused {
                let saved = try await library.indexProgress()
                try Task.checkCancellation()
                progress = saved
            }
            guard levels || rank else { return }
            let plan = try await library.analysisPlan(loudness: levels, recommendations: rank)
            try Task.checkCancellation()
            if levels { player.gains = plan.gains }
            let tracks = catalog.byID
            let folders = Dictionary(uniqueKeysWithValues: sources.filter(\.online).map { ($0.id, $0) })
            let online = Set(catalog.tracks.filter { folders[$0.sourceID] != nil }.map(\.id))
            let loud = plan.loudnessIDs.intersection(online)
            let rec = plan.recommendationIDs.intersection(online)
            var pending = loud.union(rec)
            let ids = catalog.tracks.map(\.id)
            // After radio and queued tracks, prefer work that produces both indexes.
            let shared = loud.intersection(rec)
            var order = AnalysisOrder(library: ids.filter(shared.contains) + ids.filter { !shared.contains($0) })
            pendingAnalysisIDs = rec
            if let seed = analyzingRadioID, !rec.contains(seed) { radioWait?.signal.continuation.finish() }
            var eta = LoudnessETA()
            for id in loud { if let track = tracks[id] { eta.add(duration: track.duration) } }
            var unavailable = plan.loudnessIDs.count - loud.count
            var failed = 0
            var activeLevels = 0
            var remainingLevels = loud.count
            let total = plan.gains.count + plan.loudnessIDs.count
            if rank {
                progress = AudioProgress(total: tracks.count, indexed: max(0, tracks.count - plan.recommendationIDs.count),
                                         offline: plan.recommendationIDs.count - rec.count, running: !rec.isEmpty)
            }
            var last: Double?
            var completed = 0
            @MainActor func nextID() -> String? {
                order.next(queue: player.queue, revision: player.queueRevision, index: player.index,
                           priority: analyzingRadioID ?? priorityID, pending: &pending)
            }
            let modelLimit = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))
            try await AnalysisPool.run(next: {
                guard let id = nextID() else { return nil }
                if loud.contains(id) { activeLevels += 1 }
                return id
            }, limit: { remainingLevels == 0 ? modelLimit : Int.max }, measure: { id, slot in
                guard let track = tracks[id], let source = folders[track.sourceID] else { throw CancellationError() }
                return try await plan.analyze(track, source, slot)
            }, finished: { id, result in
                if loud.contains(id) {
                    activeLevels -= 1
                    remainingLevels -= 1
                    eta.finish(duration: tracks[id]?.duration ?? 0, measured: result.gain != nil)
                    if let gain = result.gain { player.gains[id] = gain }
                    else if result.offline { unavailable += 1 }
                    else { failed += 1 }
                }
                if rec.contains(id) {
                    finishRecommendationAnalysis(id)
                    let now = ProcessInfo.processInfo.systemUptime
                    if result.indexed {
                        progress.indexed += 1
                        if let publishedAt, now - publishedAt < 3, !pendingAnalysisIDs.isEmpty {
                            unpublished = true
                        } else {
                            publishedAt = now
                            unpublished = false
                            audioRevision += 1
                        }
                    } else if result.offline { progress.offline += 1 }
                    else {
                        progress.failed += 1
                        progress.error = result.error
                    }
                    if let last {
                        let seconds = now - last
                        let previous = progress.secondsPerTrack ?? seconds
                        progress.secondsPerTrack = previous + (seconds - previous) / Double(min(completed, 40))
                    }
                    completed += 1
                    last = now
                    progress.running = progress.remaining > 0
                }
            }, progress: { _ in
                guard levels else { return }
                if remainingLevels == 0 {
                    var text = L("analyzed.of", [String(describing: player.gains.count), String(describing: total)])
                    if unavailable > 0 { text += L("analysis.unavailable.suffix", [String(describing: unavailable)]) }
                    if failed > 0 { text += L("analysis.errors.suffix", [String(describing: failed)]) }
                    loudnessStatus = text
                } else {
                    let estimate = eta.estimate().map { L("remaining") + $0 } ?? L("estimating.time")
                    loudnessStatus = L("loudness.analysis.progress", [String(describing: player.gains.count), String(describing: total), String(describing: activeLevels), String(describing: estimate)])
                }
            })
        } catch {
            Diagnostics.shared.log(.warning, .analysisFailed, failure: .classify(error))
            guard !Task.isCancelled else { return }
            if levels { loudnessStatus = error.localizedDescription }
            if rank { progress.error = error.localizedDescription }
        }
    }
}

struct LoudnessETA {
    private var remaining = 0.0
    private var samples: [(time: Double, audio: Double)]

    init(start: Double = ProcessInfo.processInfo.systemUptime) {
        samples = [(start, 0)]
    }

    private func weight(_ duration: Double) -> Double {
        duration.isFinite && duration > 0 ? duration : 200
    }

    mutating func add(duration: Double) {
        remaining += weight(duration)
    }

    mutating func finish(duration: Double, measured: Bool, now: Double = ProcessInfo.processInfo.systemUptime) {
        remaining = max(0, remaining - weight(duration))
        guard measured else { return }
        // Measure the entire pool against wall time. Overlapping jobs share the same interval.
        samples.append((now, samples[samples.count - 1].audio + weight(duration)))
        while samples.count > 2, samples[1].time <= now - 30 {
            samples.removeFirst()
        }
    }

    func estimate() -> String? {
        let start = samples[0]
        let end = samples[samples.count - 1]
        let elapsed = end.time - start.time
        guard elapsed >= 3, end.audio > start.audio else { return nil }
        return AudioProgress.estimate(seconds: remaining * elapsed / (end.audio - start.audio))
    }
}

struct AnalysisOrder {
    private var remaining: ArraySlice<String>
    private var revision: UUID?
    private var position = -1
    private var cursor = 0

    init(library: [String]) {
        remaining = library[...]
    }

    mutating func next(queue: [Track], revision: UUID, index: Int,
                       priority: String? = nil, pending: inout Set<String>) -> String? {
        if let priority, let entry = pending.remove(priority) { return entry }
        // Resume at the next candidate unless playback moved or the queue changed.
        if self.revision != revision || position != index {
            self.revision = revision
            position = index
            cursor = max(0, index + 1)
        }
        while cursor < queue.count {
            let id = queue[cursor].id
            cursor += 1
            if let entry = pending.remove(id) { return entry }
        }
        while let id = remaining.popFirst() {
            if let entry = pending.remove(id) { return entry }
        }
        return nil
    }
}

enum AnalysisPool {
    @MainActor
    static func run(thermalState: () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
                    next: () -> String?, limit: () -> Int = { Int.max },
                    measure: @escaping @Sendable (String, Int) async throws -> AudioAnalysisResult,
                    finished: (String, AudioAnalysisResult) -> Void,
                    progress: (Int) -> Void) async throws {
        try await withThrowingTaskGroup(of: (String, AudioAnalysisResult).self) { group in
            var active = 0
            var sequence = 0
            var cpu = LoudnessCPU()
            var concurrency = LoudnessConcurrency()
            let system = ProcessInfo.processInfo
            while true {
                try Task.checkCancellation()
                let capacity = concurrency.update(cpus: system.activeProcessorCount, busy: cpu.sample(),
                                                  thermal: thermalState(), lowPower: system.isLowPowerModeEnabled)
                while active < min(capacity, limit()), let id = next() {
                    try Task.checkCancellation()
                    let slot = sequence
                    group.addTask(priority: .utility) {
                        try Task.checkCancellation()
                        return (id, try await measure(id, slot))
                    }
                    sequence += 1
                    active += 1
                }
                progress(active)
                guard active > 0, let (id, result) = try await group.next() else { return }
                try Task.checkCancellation()
                active -= 1
                finished(id, result)
            }
        }
    }
}
