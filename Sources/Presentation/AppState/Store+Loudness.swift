import Foundation
import RiffDomain

extension Store {
    func refreshLoudness() {
        loudnessTask?.cancel()
        loudnessStatus = ""
        player.normalizationEnabled = normalization
        guard normalization, !closing else {
            player.gains = [:]
            return
        }
        loudnessTask = Task(priority: .utility) {
            do {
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

                while let entry = order.next(queue: player.queue, revision: player.queueRevision,
                                             index: player.index, pending: &pending) {
                    try Task.checkCancellation()
                    guard let track = catalog.byID[entry.id], !offline(track) else {
                        unavailable += 1
                        continue
                    }
                    guard let url = file(track, verifyVolume: true) else {
                        eta.finish(duration: track.duration, elapsed: nil)
                        unavailable += 1
                        continue
                    }
                    loudnessStatus = "Анализ громкости: \(player.gains.count) из \(entries.count) · Осталось \(eta.text)"
                    let start = ProcessInfo.processInfo.systemUptime
                    let gain = try await library.measureLoudness(entry, at: url)
                    try Task.checkCancellation()
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    eta.finish(duration: track.duration, elapsed: gain == nil ? nil : elapsed)
                    if let gain {
                        player.gains[entry.id] = gain
                    } else { failed += 1 }
                }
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

    var text: String {
        // Initial local benchmark: 3499 seconds of audio in 18.24 seconds.
        let rate = measured > 0 ? elapsed / measured : 18.24 / 3499
        return AudioProgress.estimate(seconds: remaining * rate)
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
