import RiffvelioLocalization
import RiffvelioDiagnostics
import Foundation
import RiffvelioDomain

extension Store {
    package func create(_ name: String, with trackIDs: [String]) {
        edit { db in
            let trace = Diagnostics.shared.begin(.playlist)
            let id = try await trace.run(.write) { try await db.createPlaylist(name) }
            if !trackIDs.isEmpty { try await db.editPlaylist(id, .append(trackIDs)) }
            try await self.refreshPlaylist(id)
            self.go(.playlist(id))
        }
    }
    package func append(_ tracks: [Track], to list: Playlist) {
        editPlaylist(list.id) { db in
            let count = try await db.editPlaylist(list.id, .append(tracks.map(\.id)))
            self.message(L("playlist.added.withCount", [String(describing: list.name)]) + trackCount(count))
        }
    }
    package func rename(_ list: Playlist, to name: String) {
        editPlaylist(list.id) { db in try await db.renamePlaylist(list.id, name) }
    }
    package func delete(_ list: Playlist) {
        editPlaylist(list.id) { db in
            try await db.deletePlaylist(list.id)
            self.removeFromNavigation(.playlist(list.id))
        }
    }
    package func change(_ t: Track, in list: Playlist, move: Int? = nil) {
        let removing = list.trackIDs.contains(t.id)
        editPlaylist(list.id) { db in
            if let move {
                try await db.editPlaylist(list.id, .move(t.id, offset: move))
                return
            }
            let command: PlaylistEdit = removing ? .remove(t.id) : .append([t.id])
            guard try await db.editPlaylist(list.id, command) > 0 else { return }
            self.message(removing ? L("removed.from", [String(describing: list.name)]) : L("playlist.added.message", [String(describing: list.name)]))
        }
    }
}
