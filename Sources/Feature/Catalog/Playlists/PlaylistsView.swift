import AppState
import CatalogFeature
import RiffDomain
import RiffUI
import SwiftUI

package struct PlaylistsView: View {
    package init() {}
    @Environment(Store.self) private var store

    package var body: some View {
        CatalogPage(.playlists) {
            Glyph("plus", "Новый плейлист", background: .raised) { store.dialog = .newPlaylist([]) }
        }
    }
}
