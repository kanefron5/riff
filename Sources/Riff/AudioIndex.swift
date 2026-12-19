import Foundation

struct IndexItem: Sendable {
    let id: String
    let stamp: String
    let ready: Bool

    func matches(_ url: URL) -> Bool {
        guard let file = try? LibraryScanner.Stamp(url) else { return false }
        return stamp == file.identity + ":" + file.signature
    }
}

extension Library {
    // Sidecar artwork changes must not invalidate audio.
    private static let stampSQL = "t.identity || ':' || substr(t.signature,1,instr(t.signature || '|','|')-1)"
    fileprivate static let joinSQL = """
        FROM current_tracks t LEFT JOIN embeddings e ON e.track_id=t.id
        AND e.version=? AND e.stamp=(\(stampSQL))
        """

    func indexItems() throws -> [IndexItem] {
        try db.query("SELECT t.id,\(Self.stampSQL),length(e.vector) \(Self.joinSQL)", [.text(Discogs.version)]) {
            IndexItem(id: $0.text(0), stamp: $0.text(1), ready: $0.integer(2) == 5120)
        }
    }

    func save(_ vector: [Float], for item: IndexItem) throws {
        try Task.checkCancellation()
        try db.execute("""
            INSERT OR REPLACE INTO embeddings(track_id,version,stamp,vector)
            SELECT t.id,?,?,? FROM current_tracks t WHERE t.id=? AND (\(Self.stampSQL))=?
            """, [.text(Discogs.version), .text(item.stamp), .blob(vector.withUnsafeBytes { Data($0) }),
                  .text(item.id), .text(item.stamp)])
    }

    func resetAudio() throws { try db.execute("DELETE FROM embeddings") }
}

// Independent WAL reader keeps ranking from delaying history writes or scans.
extension LibrarySQLite {
    func audioVectors() throws -> [String:[Float]] {
        var result = [String:[Float]]()
        _ = try query("SELECT t.id,e.vector \(Library.joinSQL) WHERE e.vector IS NOT NULL", [.text(Discogs.version)]) {
            result[$0.text(0)] = $0.vector(1)
        }
        return result
    }
}

struct AudioProgress {
    var total = 0
    var indexed = 0
    var failed = 0
    var offline = 0
    var running = false
    var error: String?
    var secondsPerTrack: Double?

    var remaining: Int { max(0, total - indexed - offline - failed) }

    static func estimate(tracks: Int, secondsPerTrack: Double? = nil) -> String {
        // Provisional rate until this run has enough samples.
        let seconds = Double(tracks) * (secondsPerTrack ?? 0.3)
        guard seconds >= 60 else { return "меньше минуты" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "около \(minutes) мин" }
        let remainder = minutes % 60
        return "около \(minutes / 60) ч" + (remainder == 0 ? "" : " \(remainder) мин")
    }
}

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
