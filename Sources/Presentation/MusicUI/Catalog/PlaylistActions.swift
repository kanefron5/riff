import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct PlaylistActions: View {
    package init(list: Playlist) {
        self.list = list
    }

    @Environment(Store.self) var store
    var list: Playlist
    package var body: some View {
        Button("Переименовать…") { store.dialog = .rename(list) }
        Button("Удалить плейлист…", role: .destructive) { store.dialog = .delete(list) }
    }
}
