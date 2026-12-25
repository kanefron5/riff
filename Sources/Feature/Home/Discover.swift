import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI
import WelcomeFeature

package struct Discover: View {
    package init(entry: NavigationEntry) {
        self.entry = entry
        _scrolling = State(initialValue: HomeScroll(entry: entry))
    }

    private let entry: NavigationEntry
    @State private var scrolling: HomeScroll
    @Environment(Store.self) var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var tint: Color?
    private var catalog: Catalog { store.catalog }

    package var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 22 : 40
            let cols = geo.size.width > 860 ? 4 : 2
            NavigationScrollView(saved: { [entry] in entry.scroll.offset }, save: { [entry] in entry.scroll.offset = $0 }) {
                VStack(alignment: .leading, spacing: 0) {
                    CatalogTabs(initialOffset: entry.horizontalOffsets["tabs"] ?? 0)
                    if store.recommendations {
                        WaveButton(start: { discovery in store.player.wave(discovery: discovery) })
                            .padding(.bottom, 16)
                    }
                    shortcuts(columns: cols, width: geo.size.width - 2 * inset)
                    if let first = catalog.tracks.first {
                        TimelineView(.everyMinute) { clock in
                            HomeAlbums(first: first, width: geo.size.width - 2 * inset, now: store.fixedDisplayDate ?? clock.date)
                        }
                        if store.releaseDiscoveryEnabled || store.isDemo {
                            HomeNewReleases(width: geo.size.width - 2 * inset)
                        }
                        if !catalog.artists.isEmpty {
                            HomeHeading(L("artists"), page: .artists)
                            CatalogGrid(pages: catalog.artistNames.prefix(10).map(Page.artist),
                                        width: geo.size.width - inset * 2, layout: .carousel, carouselID: "artists")
                        }
                    } else {
                        Welcome().padding(.top, 24)
                    }
                }
                .padding(.horizontal, inset).padding(.top, 20).padding(.bottom, 44)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .environment(scrolling)
            .onScrollPhaseChange { _, phase in
                scrolling.active = phase.isScrolling
            }
            .background(alignment: .top) {
                (tint?.opacity(colorScheme == .light ? 0.2 : 1) ?? Color.riffvelioSurface)
                    .animation(.easeInOut(duration: 0.38), value: tint)
                    .frame(height: cols == 4 ? 254 : 336)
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
}

@MainActor package func prepareDemoScreens(directory: URL, now: Date) {
    ReleaseFeed.demo.seedDemo(directory: directory, now: now)
}
