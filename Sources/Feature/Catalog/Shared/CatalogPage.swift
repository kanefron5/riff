import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI
import WelcomeFeature

package struct CatalogPage<Action: View>: View {
    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview
    private var currentEntry: NavigationEntry { preview ?? store.navigation }
    private let page: Page
    private let action: Action

    package init(_ page: Page, @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.page = page
        self.action = action()
    }

    package var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 22 : 40
            NavigationScrollView(saved: { [entry = currentEntry] in entry.scroll.offset }, save: { [entry = currentEntry] in entry.scroll.offset = $0 }) {
                VStack(alignment: .leading, spacing: 0) {
                    CatalogTabs()
                    HStack {
                        Text(page.name).font(.system(size: 28, weight: .bold))
                        Spacer()
                        action
                    }.padding(.vertical, 16)
                    if !store.catalog.tracks.isEmpty || page == .playlists {
                        CatalogGrid(pages: store.catalog.discoveryPages(for: page), width: geo.size.width - inset * 2)
                    } else { Welcome() }
                }
                .padding(.horizontal, inset).padding(.top, 20).padding(.bottom, 44)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(alignment: .top) {
                Color.riffvelioSurface.frame(height: 236)
                    .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
            }
        }
    }
}
