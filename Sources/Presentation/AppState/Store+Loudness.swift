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
                var failed = 0
                var offline = 0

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
                    guard let track = catalog.byID[entry.id], let url = file(track, verifyVolume: true) else {
                        offline += 1
                        continue
                    }
                    loudnessStatus = "Анализ громкости: \(player.gains.count) из \(entries.count)"
                    let gain = try await library.measureLoudness(entry, at: url)
                    try Task.checkCancellation()
                    if let gain {
                        player.gains[entry.id] = gain
                        player.refreshGain(for: entry.id)
                    } else { failed += 1 }
                }
                loudnessStatus = "Проанализировано: \(player.gains.count) из \(entries.count)"
                if offline > 0 { loudnessStatus += " · Недоступно: \(offline)" }
                if failed > 0 { loudnessStatus += " · Ошибок: \(failed)" }
            } catch {
                if !Task.isCancelled { loudnessStatus = error.localizedDescription }
            }
        }
    }
}
