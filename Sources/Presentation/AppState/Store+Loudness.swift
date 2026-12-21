import Foundation
import RiffDomain

extension Store {
    func refreshLoudness() {
        let previous = loudnessTask
        previous?.cancel()
        loudnessStatus = ""
        player.normalizationEnabled = normalization
        guard normalization, !closing else {
            player.gains = [:]
            return
        }
        loudnessTask = Task(priority: .utility) {
            // Wait for cancelled FFmpeg processes to exit before filling the new slots.
            await previous?.value
            do {
                try Task.checkCancellation()
                let entries = try await library.loudnessEntries()
                try Task.checkCancellation()
                player.gains = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
                    entry.gain.map { (entry.id, $0) }
                })
                var pending = Dictionary(uniqueKeysWithValues: entries.filter { $0.gain == nil }.map { ($0.id, $0) })
                var order = LoudnessOrder(library: catalog.tracks.map(\.id))
                var eta = LoudnessETA()
                for track in catalog.tracks where pending[track.id] != nil && !offline(track) {
                    eta.add(duration: track.duration)
                }
                var failed = 0
                var unavailable = 0

                let repository = library
                try await LoudnessPool.run(next: {
                    while let entry = order.next(queue: player.queue, revision: player.queueRevision,
                                                 index: player.index, pending: &pending) {
                        guard let track = catalog.byID[entry.id], !offline(track) else {
                            unavailable += 1
                            continue
                        }
                        guard let url = file(track, verifyVolume: true) else {
                            eta.finish(duration: track.duration, elapsed: nil)
                            unavailable += 1
                            continue
                        }
                        return LoudnessPool.Job(entry: entry, url: url, duration: track.duration)
                    }
                    return nil
                }, measure: { job in
                    try await repository.measureLoudness(job.entry, at: job.url)
                }, finished: { job, gain, elapsed in
                    eta.finish(duration: job.duration, elapsed: gain == nil ? nil : elapsed)
                    if let gain {
                        player.gains[job.entry.id] = gain
                    } else { failed += 1 }
                }, progress: { active in
                    let estimate = eta.estimate(workers: active)
                    loudnessStatus = "Анализ громкости: \(player.gains.count) из \(entries.count) · Одновременно: \(active) · Осталось \(estimate)"
                })
                try Task.checkCancellation()
                loudnessStatus = "Проанализировано: \(player.gains.count) из \(entries.count)"
                if unavailable > 0 { loudnessStatus += " · Недоступно: \(unavailable)" }
                if failed > 0 { loudnessStatus += " · Ошибок: \(failed)" }
            } catch {
                if !Task.isCancelled { loudnessStatus = error.localizedDescription }
            }
        }
    }
}

struct LoudnessETA {
    private var remaining = 0.0
    private var measured = 0.0
    private var elapsed = 0.0

    private func weight(_ duration: Double) -> Double {
        duration.isFinite && duration > 0 ? duration : 200
    }

    mutating func add(duration: Double) {
        remaining += weight(duration)
    }

    mutating func finish(duration: Double, elapsed seconds: Double?) {
        remaining = max(0, remaining - weight(duration))
        guard let seconds, seconds > 0 else { return }
        measured += weight(duration)
        elapsed += seconds
    }

    func estimate(workers: Int = 1) -> String {
        // Initial local benchmark: 3499 seconds of audio in 18.24 seconds.
        let rate = measured > 0 ? elapsed / measured : 18.24 / 3499
        return AudioProgress.estimate(seconds: remaining * rate / Double(max(1, workers)))
    }
}

struct LoudnessOrder {
    private var remaining: ArraySlice<String>
    private var revision: UUID?
    private var position = -1
    private var cursor = 0

    init(library: [String]) {
        remaining = library[...]
    }

    mutating func next(queue: [Track], revision: UUID, index: Int,
                       pending: inout [String: LoudnessEntry]) -> LoudnessEntry? {
        // Resume at the next candidate unless playback moved or the queue changed.
        if self.revision != revision || position != index {
            self.revision = revision
            position = index
            cursor = max(0, index + 1)
        }
        while cursor < queue.count {
            let id = queue[cursor].id
            cursor += 1
            if let entry = pending.removeValue(forKey: id) { return entry }
        }
        while let id = remaining.popFirst() {
            if let entry = pending.removeValue(forKey: id) { return entry }
        }
        return nil
    }
}

enum LoudnessPool {
    struct Job: Sendable {
        let entry: LoudnessEntry
        let url: URL
        let duration: Double
    }

    @MainActor
    static func run(thermalState: () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
                    next: () -> Job?,
                    measure: @escaping @Sendable (Job) async throws -> Double?,
                    finished: (Job, Double?, Double) -> Void,
                    progress: (Int) -> Void) async throws {
        try await withThrowingTaskGroup(of: (Job, Double?, Double).self) { group in
            var active = 0
            var cpu = LoudnessCPU()
            var concurrency = LoudnessConcurrency()
            let system = ProcessInfo.processInfo
            while true {
                try Task.checkCancellation()
                let limit = concurrency.update(cpus: system.activeProcessorCount, busy: cpu.sample(),
                                               thermal: thermalState(), lowPower: system.isLowPowerModeEnabled)
                while active < limit, let job = next() {
                    try Task.checkCancellation()
                    group.addTask(priority: .background) {
                        try Task.checkCancellation()
                        let start = ProcessInfo.processInfo.systemUptime
                        let gain = try await measure(job)
                        return (job, gain, ProcessInfo.processInfo.systemUptime - start)
                    }
                    active += 1
                }
                guard active > 0 else { return }
                progress(active)
                guard let (job, gain, seconds) = try await group.next() else { return }
                try Task.checkCancellation()
                active -= 1
                finished(job, gain, seconds)
            }
        }
    }
}
