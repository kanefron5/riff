import RiffvelioLocalization
import AppState
import CollectionFeature
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ArtistView: View {
    @Environment(Store.self) private var store
    private let name: String
    package init(name: String) { self.name = name }

    package var body: some View {
        CollectionView(page: .artist(name), colors: (Color(hex: 0x545454), Color(hex: 0x282828))) { width in
            Text(L("albums")).font(.riffvelioHeading).padding(.top, 30).padding(.bottom, 16)
            CatalogGrid(pages: store.catalog.albumsForArtist(name), width: width, discography: true)
        }
    }
}
