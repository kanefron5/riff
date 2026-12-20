import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct TrackActions: View {
    package init(track: Track, playlist: Playlist? = nil) {
        self.track = track
        self.playlist = playlist
    }

    @Environment(Store.self) var store
    let track: Track
    var playlist: Playlist? = nil
    package var body: some View {
        Button(store.liked(track) ? "Удалить из любимых" : "В любимые треки") { store.favorite(track) }
        if store.recommendations {
            Button("Радио по треку") { store.radio(track) }.disabled(store.offline(track))
        }
        Menu("Добавить в плейлист") {
            Button("Новый плейлист…") { store.dialog = .newPlaylist([track.id]) }
            Divider()
            ForEach(store.catalog.playlists) { list in
                Button { store.change(track, in: list) } label: {
                    if list.trackIDs.contains(track.id) { Label(list.name, systemImage: "checkmark") }
                    else { Text(list.name) }
                }
            }
        }
        if let playlist {
            Button("Убрать из плейлиста") { store.change(track, in: playlist) }
            Button("Переместить вверх") { store.change(track, in: playlist, move: -1) }
                .disabled(playlist.trackIDs.first == track.id)
            Button("Переместить вниз") { store.change(track, in: playlist, move: 1) }
                .disabled(playlist.trackIDs.last == track.id)
        }
        Button("Играть следующей") {
            store.player.enqueue(track, next: true)
            store.message("Добавлено в очередь")
        }
        Button("Добавить в конец очереди") {
            store.player.enqueue(track)
            store.message("Добавлено в конец очереди")
        }
        Divider()
        ForEach(track.artists, id: \.self) { name in
            Button("К исполнителю · " + name) { store.go(.artist(name)) }
        }
        Button("К альбому · " + track.album) { store.go(.album(track.albumKey)) }
        Divider()
        Button("Показать в Finder") {
            if let url = store.file(track) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }.disabled(store.offline(track))
    }
}
