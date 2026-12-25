import CollectionFeature
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct TracksView: View {
    package init() {}

    package var body: some View {
        CollectionView(page: .tracks, colors: (Color(hex: 0x227666), Color(hex: 0x123830)))
    }
}
