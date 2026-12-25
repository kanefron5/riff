import Foundation
import RiffvelioDomain

@MainActor
final class PlayerPersistence {
    var directory: URL?
    private let writer = DispatchQueue(label: "Riffvelio.playback", qos: .utility)
    private var revision: UUID?
    private(set) var savedPosition = 0.0

    func close() {
        writer.sync {}
        directory = nil
    }

    struct Playback: Codable {
        let revision: UUID
        let queue: PlayerQueue.Snapshot
        let mix: Mix?
        let mixProgress: Int?
        let recent: [String]
        let manual: Bool
        let suppressContinuation: Bool
        let repeatMode: RepeatMode
        let elapsed: Double
        let listenID: String?
    }

    private struct Position: Codable {
        let revision: UUID
        let elapsed: Double
    }

    // Only the small cursor changes during playback. A stale cursor must
    // never apply to a different occurrence, even for duplicate tracks.
    func savePosition(_ elapsed: Double) {
        guard let directory, let revision else { return }
        savedPosition = elapsed
        let position = Position(revision: revision, elapsed: elapsed)
        writer.async {
            try? JSONEncoder().encode(position).write(to: directory.appendingPathComponent("Position.json"), options: .atomic)
        }
    }

    func save(_ state: Playback?) {
        guard let directory else { return }
        let url = directory.appendingPathComponent("Playback.json")
        guard let state else {
            if revision != nil { writer.async { try? FileManager.default.removeItem(at: url) } }
            revision = nil
            return
        }
        revision = state.revision
        savedPosition = state.elapsed
        writer.async {
            try? JSONEncoder().encode(state).write(to: url, options: .atomic)
        }
    }

    func load(catalog: [String: Track]) -> (Playback, PlayerQueue, Double)? {
        guard let directory else { return nil }
        func read<T: Decodable>(_ name: String) -> T? {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        guard let state: Playback = read("Playback.json"),
              let restored = PlayerQueue(state.queue, catalog: catalog), let track = restored.current else { return nil }
        let position: Position? = read("Position.json")
        let time = position.flatMap { $0.revision == state.revision ? $0.elapsed : nil } ?? state.elapsed
        revision = state.revision
        let duration = track.duration
        savedPosition = max(0, duration > 0 ? min(time, max(0, duration - 0.01)) : time)
        return (state, restored, savedPosition)
    }
}
