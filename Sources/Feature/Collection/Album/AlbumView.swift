import CollectionFeature
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct AlbumView: View {
    private let key: String
    package init(key: String) { self.key = key }

    package var body: some View {
        CollectionView(page: .album(key), colors: (Color(hex: 0x504552), Color(hex: 0x282029)))
    }
}
