import RiffUI
import SwiftUI

@Observable final class HomeScroll {
    var active = false
}

struct Discover: View {
    @State private var scrolling = HomeScroll()
    @Environment(Store.self) var store
    @State private var tint: Color?
    private var catalog: Catalog { store.catalog }

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 22 : 40
            let cols = geo.size.width > 860 ? 4 : 2
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach([Page.home, .tracks, .albums, .artists, .playlists]) { page in
                                Chip(title: page == .home ? "Все" : page == .tracks ? "Треки" : page.name, active: page == store.page) { store.go(page) }
                            }
                        }
                    }.scrollIndicators(.hidden).padding(.bottom, 16)
                    if store.page == .home {
                        if store.recommendations {
                            GreenButton(title: "Моя волна", icon: "waveform") { store.player.wave() }
                                .padding(.bottom, 16)
                        }
                        shortcuts(columns: cols, width: geo.size.width - 2 * inset)
                        if let first = catalog.tracks.first {
                            FeaturedAlbum(track: first, width: geo.size.width - 2*inset).padding(.top, 32)
                            if !catalog.albums.isEmpty {
                                section("Недавно добавленные альбомы", page: .albums)
                                CatalogGrid(pages: catalog.albumKeys.prefix(5).map { Page.album($0) }, width: geo.size.width - inset * 2, singleRow: true)
                            }
                            if !catalog.artists.isEmpty {
                                section("Исполнители", page: .artists)
                                CatalogGrid(pages: catalog.artistNames.prefix(5).map { Page.artist($0) }, width: geo.size.width - inset * 2, singleRow: true)
                            }
                        } else {
                            Welcome().padding(.top, 24)
                        }
                    } else {
                        HStack {
                            Text(store.page.name).font(.system(size: 28, weight: .bold))
                            Spacer()
                            if store.page == .playlists {
                                Glyph("plus", "Новый плейлист", background: .raised) { store.dialog = .newPlaylist([]) }
                            }
                        }.padding(.vertical, 16)
                        if !catalog.tracks.isEmpty || store.page == .playlists {
                            CatalogGrid(pages: catalog.discoveryPages(for: store.page), width: geo.size.width - inset * 2)
                        } else { Welcome() }
                    }
                }
                .padding(.horizontal, inset).padding(.top, 20).padding(.bottom, 44)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .environment(store.page == .home ? scrolling : nil)
            .onScrollPhaseChange { _, phase in
                scrolling.active = phase.isScrolling
            }
            .background(alignment: .top) {
                (tint ?? Color.riffSurface)
                    .animation(.easeInOut(duration: 0.38), value: tint)
                    .frame(height: store.page == .home ? (cols == 4 ? 254 : 336) : 236)
                    .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
            }
        }
    }

    // Keep every shortcut mounted so scrolling never changes the grid's measured height.
    private func shortcuts(columns: Int, width: CGFloat) -> some View {
        let pages = catalog.homeShortcuts(recentTrackID: store.listens.first?.trackID)
        let cellWidth = max(0, (width - 8 * CGFloat(columns - 1)) / CGFloat(columns))
        let rows = (pages.count + columns - 1) / columns
        return VStack(spacing: 8) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if index < pages.count {
                            QuickLink(page: pages[index], home: true).id(pages[index]).frame(width: cellWidth)
                        } else {
                            Color.clear.frame(width: cellWidth)
                        }
                    }
                }.frame(height: 48)
            }
        }.onPreferenceChange(ShortcutTintKey.self) { tint = $0 }
    }

    private func section(_ title: String, page: Page) -> some View {
        Button { store.go(page) } label: {
            Text(title).font(.system(size: 23, weight: .bold)).lineLimit(1)
        }.padding(.top, 30).padding(.bottom, 10)
    }
}
