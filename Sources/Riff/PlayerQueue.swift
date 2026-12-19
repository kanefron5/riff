import Foundation

enum RepeatMode: String, Sendable {
    case off, all, one
}

/// Original offsets, rather than track IDs, make shuffle reversible even when
/// the same track occurs more than once, or entries are added or removed.
struct PlayerQueue {
    private(set) var tracks: [Track] = []
    private(set) var index = -1
    private(set) var shuffled = false
    private var offsets: [Int] = []
    private var nextOffset = 0

    var current: Track? { tracks.indices.contains(index) ? tracks[index] : nil }

    mutating func replace(with collection: [Track], at position: Int) {
        guard collection.indices.contains(position) else { return }
        tracks = collection
        index = position
        offsets = Array(tracks.indices)
        nextOffset = tracks.count
        if shuffled { mix() }
    }

    mutating func select(_ position: Int) {
        guard tracks.indices.contains(position) else { return }
        index = position
    }

    mutating func append(_ track: Track) {
        tracks.append(track)
        offsets.append(nextOffset)
        nextOffset += 1
        if index < 0 { index = 0 }
    }

    mutating func remove(at position: Int) {
        guard tracks.indices.contains(position) else { return }
        tracks.remove(at: position)
        offsets.remove(at: position)
        if index > position || index == tracks.count { index -= 1 }
    }

    mutating func toggleShuffle() {
        shuffled.toggle()
        guard current != nil else { return }
        if shuffled {
            mix()
        } else {
            let selectedOffset = offsets[index]
            let positions = offsets.indices.sorted { offsets[$0] < offsets[$1] }
            tracks = positions.map { tracks[$0] }
            offsets = positions.map { offsets[$0] }
            index = offsets.firstIndex(of: selectedOffset) ?? 0
        }
    }

    private mutating func mix() {
        let positions = [index] + tracks.indices.filter { $0 != index }.shuffled()
        tracks = positions.map { tracks[$0] }
        offsets = positions.map { offsets[$0] }
        index = 0
    }

    func nextIndex(repeating mode: RepeatMode, automatic: Bool) -> Int? {
        guard current != nil else { return nil }
        if automatic && mode == .one { return index }
        if index + 1 < tracks.count { return index + 1 }
        return mode == .all ? 0 : nil
    }
}

/// One session survives pauses, seeks, and reconnection. Only increments of the
/// playback head while rendering audio count. A seek always resets the baseline.
struct PlayerSession {
    private(set) var listen: Listen
    private var baseline: Double
    private var saved: Double = 0

    init(trackID: String, position: Double, repeated: Bool, manual: Bool = false) {
        listen = Listen(id: UUID().uuidString, trackID: trackID, started: Date(), seconds: 0, repeated: repeated, manual: manual)
        baseline = position
    }

    mutating func rebase(to position: Double) {
        baseline = position
    }

    mutating func sample(_ position: Double) {
        guard position.isFinite, position > baseline else { return }
        listen.seconds += position - baseline
        baseline = position
    }

    mutating func checkpoint(force: Bool) -> Listen? {
        guard listen.seconds > saved, force || listen.seconds - saved >= 5 else { return nil }
        saved = listen.seconds
        return listen
    }
}
