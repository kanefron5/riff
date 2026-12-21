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
            let limit = min(pending.count, 4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))
            var available = try (0..<limit).map { _ in try Discogs() }
            var queue = pending.makeIterator()
            let clock = SuspendingClock()
            var last = clock.now
            var completed = 0
            try await withThrowingTaskGroup(of: (Discogs, Outcome).self) { group in
                while true {
                    try Task.checkCancellation()
                    while let worker = available.last, let item = queue.next() {
                        available.removeLast()
                        group.addTask(priority: .background) {
                            let outcome = try await process(item, worker: worker, library: library,
                                                            catalog: catalog, folders: folders)
                            return (worker, outcome)
                        }
                    }
                    guard let (worker, outcome) = try await group.next() else { break }
                    available.append(worker)
                    switch outcome {
                    case .indexed: state.indexed += 1
                    case .offline: state.offline += 1
                    case .failed(let message):
                        state.failed += 1
                        state.error = message
                    }
                    // Measure throughput across workers, ignoring the first cold prediction.
                    let now = clock.now
                    let elapsed = last.duration(to: now).components
                    if completed > 0 {
                        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                        let previous = state.secondsPerTrack ?? seconds
                        state.secondsPerTrack = previous + (seconds - previous) / Double(min(completed, 40))
                    }
                    last = now
                    completed += 1
                    try Task.checkCancellation()
                    await update(state)
                }
            }
        } catch { state.error = error.localizedDescription }
        state.running = false
        if !Task.isCancelled { await update(state) }
    }

    private enum Outcome: Sendable {
        case indexed, offline, failed(String)
    }

    private static func process(_ item: IndexItem, worker: Discogs, library: Library,
                                catalog: Catalog, folders: [String: Source]) async throws -> Outcome {
        try Task.checkCancellation()
        guard let track = catalog.byID[item.id], let source = folders[track.sourceID],
              let root = LibraryVolumes.resolve(source) else { return .offline }
        let url = root.appendingPathComponent(track.path)
        do {
            guard item.matches(url) else { throw LibraryScanner.interrupted }
            let vector = try await worker.analyze(url, duration: track.duration)
            guard item.matches(url), LibraryVolumes.resolve(source) == root else {
                throw LibraryScanner.interrupted
            }
            try await library.save(vector, for: item)
            return .indexed
        } catch {
            try Task.checkCancellation()
            return .failed("\(track.title) · \(error.localizedDescription)")
        }
    }
}
