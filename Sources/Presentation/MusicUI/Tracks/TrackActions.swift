import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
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
        Button(store.liked(track) ? L("remove.from.favorites") : L("add.to.favorites")) { store.favorite(track) }
        if store.recommendations {
            Button(L("track.radio")) { store.radio(track) }.disabled(store.offline(track))
        }
        Menu(L("add.to.playlist")) {
            Button(L("playlist.new.menu")) { store.dialog = .newPlaylist([track.id]) }
            Divider()
            ForEach(store.catalog.playlists) { list in
                Button { store.change(track, in: list) } label: {
                    if list.trackIDs.contains(track.id) { Label(list.name, systemImage: "checkmark") }
                    else { Text(list.name) }
                }
            }
        }
        if let playlist {
            Button(L("remove.from.playlist")) { store.change(track, in: playlist) }
            Button(L("move.up")) { store.change(track, in: playlist, move: -1) }
                .disabled(playlist.trackIDs.first == track.id)
            Button(L("move.down")) { store.change(track, in: playlist, move: 1) }
                .disabled(playlist.trackIDs.last == track.id)
        }
        Button(L("play.next")) {
            store.player.enqueue(track, next: true)
            store.message(L("added.to.queue"))
        }
        Button(L("add.to.end.of.queue")) {
            store.player.enqueue(track)
            store.message(L("added.to.end.of.queue"))
        }
        Divider()
        ForEach(track.artists, id: \.self) { name in
            Button(L("to.artist") + MetadataPlaceholder.display(name)) { store.go(.artist(name)) }
        }
        Button(L("to.album") + MetadataPlaceholder.display(track.album)) { store.go(.album(track.albumKey)) }
        Divider()
        Button(L("show.in.finder")) {
            if let url = store.file(track) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }.disabled(store.offline(track))
    }
}
