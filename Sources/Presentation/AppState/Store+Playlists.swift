import Foundation
import RiffDomain

extension Store {
    package func create(_ name: String, with trackIDs: [String]) {
        edit { db in
            let id = try await db.createPlaylist(name)
            if !trackIDs.isEmpty { try await db.setTracks(id, trackIDs) }
            self.go(.playlist(id))
        }
    }
    package func append(_ tracks: [Track], to list: Playlist) {
        edit { db in
            guard let ids = self.catalog.playlists.first(where: { $0.id == list.id })?.trackIDs else { return }
            let present = Set(ids)
            let additions = tracks.map(\.id).filter { !present.contains($0) }
            try await db.setTracks(list.id, ids + additions)
            self.message("Добавлено в «\(list.name)» • " + trackCount(additions.count))
        }
    }
    package func rename(_ list: Playlist, to name: String) {
        edit { db in try await db.renamePlaylist(list.id, name) }
    }
    package func delete(_ list: Playlist) {
        edit { db in
            try await db.deletePlaylist(list.id)
            self.removeFromNavigation(.playlist(list.id))
        }
    }
    package func change(_ t: Track, in list: Playlist, move: Int? = nil) {
        edit { db in
            guard var ids = self.catalog.playlists.first(where: { $0.id == list.id })?.trackIDs else { return }
            if let i = ids.firstIndex(of: t.id) {
                if let move {
                    guard ids.indices.contains(i+move) else { return }
                    ids.swapAt(i,i+move)
                } else { ids.remove(at: i) }
            } else { ids.append(t.id) }
            try await db.setTracks(list.id, ids)
            if move == nil { self.message(ids.contains(t.id) ? "Добавлено в «\(list.name)»" : "Удалено из «\(list.name)»") }
        }
    }
}
