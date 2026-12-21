import Foundation
import RiffDomain

extension Store {
    func refreshLoudness() {
        loudnessTask?.cancel()
        loudnessStatus = ""
        guard normalization, !closing else {
            player.gains = [:]
            player.refreshGain()
            return
        }
        loudnessTask = Task(priority: .utility) {
            do {
                let entries = try await library.loudnessEntries()
                try Task.checkCancellation()
                player.gains = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
                    entry.gain.map { (entry.id, $0) }
                })
                player.refreshGain()
                var pending = Dictionary(uniqueKeysWithValues: entries.filter { $0.gain == nil }.map { ($0.id, $0) })
                var remaining = catalog.tracks.reversed().map(\.id)
                var eta = LoudnessETA()
                for track in catalog.tracks where pending[track.id] != nil && !offline(track) {
                    eta.add(duration: track.duration)
                }
                var failed = 0
                var unavailable = 0

                @MainActor func next() -> LoudnessEntry? {
                    if let track = player.current, let entry = pending.removeValue(forKey: track.id) { return entry }
                    for track in player.queue.dropFirst(max(0, player.index + 1)).prefix(25) {
                        if let entry = pending.removeValue(forKey: track.id) { return entry }
                    }
                    while let id = remaining.popLast() {
                        if let entry = pending.removeValue(forKey: id) { return entry }
                    }
                    return nil
                }

                while let entry = next() {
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
                        player.refreshGain(for: entry.id)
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
