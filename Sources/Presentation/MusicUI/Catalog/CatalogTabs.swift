import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct CatalogTabs: View {
    @Environment(Store.self) private var store
    package init(initialOffset: CGFloat = 0) {
        _position = State(initialValue: ScrollPosition(x: initialOffset))
    }
    @State private var position: ScrollPosition

    package var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach([Page.home, .tracks, .albums, .artists, .playlists]) { page in
                    Chip(title: page == .home ? "Все" : page == .tracks ? "Треки" : page.name, active: page == store.page) { store.go(page) }
                }
            }
        }
        .scrollPosition($position)
        .modifier(HomeHorizontalRestoration(section: "tabs"))
        .scrollIndicators(.hidden).padding(.bottom, 16)
    }
}
