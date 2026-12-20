import CollectionFeature
import RiffDomain
import RiffUI
import SwiftUI

package struct PlaylistView: View {
    private let id: String
    package init(id: String) { self.id = id }

    package var body: some View {
        CollectionView(page: .playlist(id), colors: (Color(hex: 0x46516f), Color(hex: 0x202534)),
                       emptyTitle: "Плейлист пока пуст",
                       emptyHint: "Откройте меню трека и выберите «Добавить в плейлист».")
    }
}
