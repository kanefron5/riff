import Foundation
import RiffvelioDomain

package enum RepeatMode: String, Sendable, Codable {
    case off, all, one
}

/// Original offsets, rather than track IDs, make shuffle reversible even when
/// the same track occurs more than once, or entries are added or removed.
struct PlayerQueue {
    private(set) var revision = UUID()
    private(set) var tracks: [Track] = [] {
        didSet { revision = UUID() }
    }
    private(set) var index = -1
    private(set) var shuffled = false
    private var offsets: [(order: Int, manual: Bool)] = []
    private var nextOffset = 0

    var current: Track? { tracks.indices.contains(index) ? tracks[index] : nil }

    func matches(_ collection: [Track]) -> Bool {
        guard tracks.count == collection.count else { return false }
        if shuffled { return tracks.map(\.id).sorted() == collection.map(\.id).sorted() }
        return tracks.elementsEqual(collection) { $0.id == $1.id }
    }

    mutating func replace(with collection: [Track], at position: Int) {
        guard collection.indices.contains(position) else { return }
        tracks = collection
        index = position
        offsets = tracks.indices.map { ($0, false) }
        nextOffset = tracks.count
        if shuffled { mix() }
    }

    mutating func refreshMetadata(from catalog: [String: Track]) {
        var updated = tracks
        var changed = false
        for (index, track) in tracks.enumerated() {
            guard let latest = catalog[track.id],
                  latest.artwork != track.artwork || latest.lyricsLookupKey != track.lyricsLookupKey else { continue }
            updated[index].artwork = latest.artwork
            updated[index].artist = latest.artist
            updated[index].title = latest.title
            updated[index].album = latest.album
            updated[index].duration = latest.duration
            changed = true
        }
        if changed { tracks = updated }
    }

    mutating func select(_ position: Int) {
        guard tracks.indices.contains(position) else { return }
        index = position
    }

    mutating func append(_ track: Track, manual: Bool = false) {
        tracks.append(track)
        offsets.append((nextOffset, manual))
        nextOffset += 1
        if index < 0 { index = 0 }
    }

    mutating func insertNext(_ track: Track) {
        guard current != nil else { return append(track, manual: true) }
        // Keep the insertion next to the current occurrence after shuffle is disabled.
        let offset = offsets[index].order + 1
        for i in offsets.indices where offsets[i].order >= offset { offsets[i].order += 1 }
        tracks.insert(track, at: index + 1)
        offsets.insert((offset, true), at: index + 1)
        nextOffset += 1
    }

    mutating func consumeManualRequest() -> Bool {
        guard offsets.indices.contains(index), offsets[index].manual else { return false }
        offsets[index].manual = false
        return true
    }

    mutating func remove(at position: Int) {
        guard tracks.indices.contains(position) else { return }
        tracks.remove(at: position)
        offsets.remove(at: position)
        if index > position || index == tracks.count { index -= 1 }
    }

    /// Move an occurrence before the destination row (or to the end).
    @discardableResult
    mutating func move(from source: Int, to destination: Int) -> Bool {
        guard tracks.indices.contains(source), (0...tracks.count).contains(destination),
              destination != source, destination != source + 1 else { return false }
        let target = destination > source ? destination - 1 : destination
        let track = tracks.remove(at: source)
        let offset = offsets.remove(at: source)
        tracks.insert(track, at: target)
        offsets.insert(offset, at: target)
        if index == source { index = target }
        else if source < index && index <= target { index -= 1 }
        else if target <= index && index < source { index += 1 }
        if !shuffled {
            for i in offsets.indices { offsets[i].order = i }
            nextOffset = offsets.count
        }
        return true
    }

    mutating func toggleShuffle() {
        shuffled.toggle()
        guard current != nil else { return }
        if shuffled {
            mix()
        } else {
            let selectedIndex = index
            let positions = offsets.indices.sorted { offsets[$0].order < offsets[$1].order }
            tracks = positions.map { tracks[$0] }
            offsets = positions.map { offsets[$0] }
            index = positions.firstIndex(of: selectedIndex) ?? 0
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

extension PlayerQueue {
    struct Snapshot: Codable {
        struct Entry: Codable {
            let id: String
            let order: Int
            let manual: Bool
        }
        let entries: [Entry]
        let shuffled: Bool
        let index: Int
    }

    var snapshot: Snapshot {
        Snapshot(entries: tracks.indices.map {
            .init(id: tracks[$0].id, order: offsets[$0].order, manual: offsets[$0].manual)
        }, shuffled: shuffled, index: index)
    }

    init?(_ snapshot: Snapshot, catalog: [String: Track]) {
        guard snapshot.entries.indices.contains(snapshot.index) else { return nil }
        shuffled = snapshot.shuffled
        for (i, entry) in snapshot.entries.enumerated() {
            guard let track = catalog[entry.id] else { continue }
            guard (0..<Int.max - 1).contains(entry.order) else { return nil }
            if i == snapshot.index { index = tracks.count }
            tracks.append(track)
            offsets.append((entry.order, entry.manual))
            nextOffset = max(nextOffset, entry.order + 1)
        }
        guard current != nil else { return nil }
    }
}

extension PlayerSession {
    init(resuming event: Listen, at position: Double) {
        listen = event
        baseline = position
        saved = event.seconds
    }
}
