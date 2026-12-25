import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct PlaylistActions: View {
    package init(list: Playlist) {
        self.list = list
    }

    @Environment(Store.self) var store
    var list: Playlist
    package var body: some View {
        Button(L("rename")) { store.dialog = .rename(list) }
        Button(L("playlist.delete.menu"), role: .destructive) { store.dialog = .delete(list) }
    }
}
