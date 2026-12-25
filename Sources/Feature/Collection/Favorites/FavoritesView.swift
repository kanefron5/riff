import RiffvelioLocalization
import CollectionFeature
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct FavoritesView: View {
    package init() {}

    package var body: some View {
        CollectionView(page: .favorites, colors: (Color(hex: 0x503b9c), Color(hex: 0x271c4b)),
                       emptyTitle: L("favorite.tracks.will.appear.here"),
                       emptyHint: L("click.the.plus.next.to"))
    }
}
