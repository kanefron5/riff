import CollectionFeature
import RiffDomain
import RiffUI
import SwiftUI

package struct FavoritesView: View {
    package init() {}

    package var body: some View {
        CollectionView(page: .favorites, colors: (Color(hex: 0x503b9c), Color(hex: 0x271c4b)),
                       emptyTitle: "Здесь будут любимые треки",
                       emptyHint: "Нажмите плюс рядом с названием трека.")
    }
}
