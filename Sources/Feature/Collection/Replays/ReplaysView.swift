import RiffvelioLocalization
import CollectionFeature
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ReplaysView: View {
    package init() {}

    package var body: some View {
        CollectionView(page: .replays, colors: (Color(hex: 0x9a395a), Color(hex: 0x41182a)),
                       emptyTitle: L("no.repeats.yet"),
                       emptyHint: L("play.the.track.again.to"))
    }
}
