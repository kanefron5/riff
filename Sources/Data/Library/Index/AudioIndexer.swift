import Foundation
import RiffDomain

enum AudioIndexer {
    static func run(library: Library, catalog: Catalog, sources: [Source],
                    priorityID: String? = nil, update: @MainActor (AudioProgress) -> Void) async {
        var state = AudioProgress()
        do {
            let items = try await library.indexItems()
            let folders = Dictionary(uniqueKeysWithValues: sources.filter(\.online).map { ($0.id,$0) })
            state.total = items.count
            var pending = items.filter { item in
                if item.ready { state.indexed += 1; return false }
                guard let track = catalog.byID[item.id], folders[track.sourceID] != nil else {
                    state.offline += 1
                    return false
                }
                return true
            }
            try Task.checkCancellation()
            state.running = !pending.isEmpty
            await update(state)
            guard !pending.isEmpty else { return }
            if let priorityID, let index = pending.firstIndex(where: { $0.id == priorityID }) {
                pending.swapAt(0, index)
            }
            let model = try Discogs()
            let clock = SuspendingClock()
            var samples = 0
            for item in pending {
                let start = clock.now
                try Task.checkCancellation()
                guard let track = catalog.byID[item.id], let source = folders[track.sourceID],
                      let root = LibraryVolumes.resolve(source) else {
                    state.offline += 1
                    continue
                }
                let url = root.appendingPathComponent(track.path)
                do {
                    guard item.matches(url) else { throw LibraryScanner.interrupted }
                    let vector = try await model.analyze(url, duration: track.duration)
                    guard item.matches(url), LibraryVolumes.resolve(source) == root else {
                        throw LibraryScanner.interrupted
                    }
                    try await library.save(vector, for: item)
                    state.indexed += 1
                    let elapsed = start.duration(to: clock.now).components
                    // Include the 50 ms throttle between files. Ignore the first cold prediction.
                    let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18 + 0.05
                    if samples > 0 {
                        let previous = state.secondsPerTrack ?? seconds
                        state.secondsPerTrack = previous + (seconds - previous) / Double(min(samples, 40))
                    }
                    samples += 1
                } catch {
                    try Task.checkCancellation()
                    state.failed += 1
                    state.error = "\(track.title) · \(error.localizedDescription)"
                }
                await update(state)
                try await Task.sleep(for: .milliseconds(50))
            }
        } catch { state.error = error.localizedDescription }
        state.running = false
        if !Task.isCancelled { await update(state) }
    }
}
