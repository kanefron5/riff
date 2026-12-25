import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI
import WelcomeFeature

package struct CollectionView<Supplement: View>: View {
    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview
    private let make: (NavigationEntry) -> CollectionContentView<Supplement>

    package init(page: Page, colors: (Color, Color), emptyTitle: String = L("no.tracks.found"),
                 emptyHint: String = L("try.another.query.or.filter"),
                 @ViewBuilder footer: @escaping (CGFloat) -> Supplement = { _ in EmptyView() }) {
        make = { CollectionContentView(entry: $0, page: page, colors: colors, emptyTitle: emptyTitle,
                                       emptyHint: emptyHint, footer: footer) }
    }

    package init(results: [Track], revision: UUID, loading: Bool, lyricIDs: Set<String> = [], @ViewBuilder header: @escaping () -> Supplement) {
        make = { CollectionContentView(entry: $0, results: results, revision: revision, loading: loading, lyricIDs: lyricIDs, header: header) }
    }

    package var body: some View { make(preview ?? store.navigation) }
}

private struct CollectionContentView<Supplement: View>: View {
    private let colors: (Color, Color)
    private let emptyTitle: String
    private let emptyHint: String
    private let supplement: (CGFloat) -> Supplement

    init(entry: NavigationEntry, page: Page, colors: (Color, Color), emptyTitle: String = L("no.tracks.found"),
                 emptyHint: String = L("try.another.query.or.filter"),
                 @ViewBuilder footer: @escaping (CGFloat) -> Supplement = { _ in EmptyView() }) {
        _model = State(initialValue: CollectionViewModel(entry: entry))
        self.page = page
        self.colors = colors
        self.emptyTitle = emptyTitle
        self.emptyHint = emptyHint
        lyricIDs = []
        searchResults = []
        searchRevision = nil
        searchingNow = false
        supplement = footer
    }

    init(entry: NavigationEntry, results: [Track], revision: UUID, loading: Bool, lyricIDs: Set<String>, @ViewBuilder header: @escaping () -> Supplement) {
        _model = State(initialValue: CollectionViewModel(entry: entry))
        self.lyricIDs = lyricIDs
        page = .search
        searchResults = results
        searchRevision = revision
        searchingNow = loading
        colors = (.clear, .clear)
        emptyTitle = L("no.tracks.found")
        emptyHint = L("try.another.query.or.filter")
        supplement = { _ in header() }
    }

    private var rowHeight: CGFloat { lyricIDs.isEmpty ? 56 : 76 }
    private let lyricIDs: Set<String>
    private let searchResults: [Track]
    private let searchRevision: UUID?
    private let searchingNow: Bool
    @State private var model: CollectionViewModel
    @Environment(Store.self) var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.navigationPreview) private var preview
    private var entry: NavigationEntry { preview ?? store.navigation }
    let page: Page
    @State private var scrollPosition = ScrollPosition()
    @State private var restored = false
    @State private var tableTop: CGFloat = 0
    @State private var offset: CGFloat = 0
    @FocusState private var focused: Bool
    private struct RestoreKey: Equatable {
        let search: UUID?
        let loading: Bool
    }
    private struct TableVersion: Equatable {
        let layout: UUID
        let width: CGFloat
    }

    private var playlist: Playlist? {
        store.catalog.playlists.first { $0.id == page.playlistID }
    }

    package var body: some View {
        let c = store.catalog
        let revision = searchRevision ?? c.revision
        let request = Request(page: page, catalog: c.revision, artistsOnly: c.albumArtistsOnly,
                              history: page == .replays || page.isArtist ? store.historyRevision : nil,
                              search: revision, genre: model.genre, filter: model.filter, sort: model.sort)
        Group {
            if let snapshot = model.snapshot {
                collection(snapshot)
            } else if preview == nil {
                ProgressView()
            } else {
                Color.paneRI
            }
        }
        .task(id: request) {
            await model.update(page: page, catalog: c, history: store.listens, historyRevision: store.historyRevision,
                               search: searchResults, revision: revision)
        }
    }

    private struct Request: Equatable {
        let page: Page
        let catalog: UUID
        let artistsOnly: Bool
        let history: UUID?
        let search: UUID
        let genre: String?
        let filter: String
        let sort: TrackSortOrder
    }

    private func collection(_ snapshot: (CollectionViewModel.Key, HistoryStats, CollectionContent)) -> some View {
        let (key, stats, content) = snapshot
        let items = content.items
        let shown = content.shown
        let unavailableGenre = content.activeGenre == nil ? key.genre : nil
        let previewCount = content.previewCount
        let collapsible = content.collapsible
        return GeometryReader { geo in
            let width = geo.size.width
            let artworkSize = max(100, min(224, width * 0.214))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if page == .search {
                        supplement(width)
                    } else {
                        CollectionHeader(page: page, content: content, stats: stats, size: artworkSize, scheme: colors)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        CollectionControls(page: page, playlist: playlist, tracks: shown, width: width,
                                           sort: $model.sort, filter: $model.filter, searching: Bindable(entry).searching, focused: $focused)
                        if !page.isArtist && !page.isAlbum && content.showsGenres {
                            HStack(spacing: 8) {
                                if content.activeGenre != nil {
                                    Glyph("xmark", L("all.genres"), size: 14, background: .raised) { model.genre = nil }
                                }
                                ScrollView(.horizontal) {
                                    HStack(spacing: 8) {
                                        ForEach(content.genres, id: \.self) { tag in
                                            Chip(title: tag, active: content.activeGenre == tag) {
                                                model.genre = model.genre == tag ? nil : tag
                                            }
                                        }
                                    }
                                }.scrollIndicators(.hidden)
                            }.padding(.top, 7).padding(.bottom, 11)
                        }
                        if page.isArtist {
                            Text(L("track.plural")).font(.riffvelioHeading).padding(.top, 8).padding(.bottom, 16)
                        } else if !shown.isEmpty {
                            TrackHeader(width: width, page: page)
                        }
                        if shown.isEmpty { empty }
                        if !shown.isEmpty {
                            let count = collapsible && !entry.expanded ? previewCount : shown.count
                            let list = playlist
                            ReusableTable(version: TableVersion(layout: model.layoutID, width: width), count: count,
                                          height: rowHeight, embedded: true) { index in
                                let track = shown[index]
                                SongRow(track: track, position: index, width: width, page: page, playlist: list, lyricMatch: lyricIDs.contains(track.id), height: rowHeight,
                                        count: stats.perTrack[track.id]?.times ?? 0) {
                                    store.player.play(shown, at: index)
                                }.id(track.id)
                            }.frame(height: CGFloat(count) * rowHeight)
                                .onGeometryChange(for: CGFloat.self) {
                                    $0.frame(in: .named("collectionScroll")).minY
                                } action: { y in
                                    tableTop = y + offset
                                }
                        }
                        if collapsible {
                            Button(entry.expanded ? L("collapse") : L("more")) {
                                if entry.expanded { scrollPosition.scrollTo(edge: .top) }
                                entry.expanded.toggle()
                            }
                            .buttonStyle(.plain).handCursor()
                            .font(.riffvelioBold)
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                        }
                        if page != .search && !items.isEmpty { supplement(width - 32) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        if page != .search {
                            LinearGradient(colors: [colors.1.opacity(colorScheme == .light ? 0.12 : 0.62), .paneRI], startPoint: .top, endPoint: .bottom)
                                .frame(height: 190)
                        }
                    }
                }
            }
            .coordinateSpace(name: "collectionScroll")
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentOffset.y + $0.contentInsets.top) } action: { _, y in
                offset = y
                guard restored else { return }
                var saved = NavigationScroll()
                saved.offset = y
                let index = Int(max(0, y - tableTop) / rowHeight)
                if y >= tableTop, index < shown.count {
                    saved.row = index
                    saved.trackID = shown[index].id
                    for distance in 1...4 {
                        for delta in [distance, -distance] {
                            let neighbor = index + delta
                            if shown.indices.contains(neighbor) {
                                saved.neighbors.append(.init(id: shown[neighbor].id, distance: delta))
                            }
                        }
                    }
                }
                entry.scroll = saved
            }
            .onChange(of: model.snapshot?.0.catalog) { old, new in
                guard restored, old != nil, old != new else { return }
                let saved = entry.scroll
                scrollPosition.scrollTo(y: saved.restoredOffset(ids: shown.map(\.id)))
            }
            .task(id: RestoreKey(search: model.snapshot?.0.search, loading: searchingNow)) {
                guard !restored, !searchingNow, model.snapshot?.0.search == (searchRevision ?? store.catalog.revision) else { return }
                let saved = entry.scroll
                if saved.offset > 0 {
                    scrollPosition.scrollTo(y: saved.restoredOffset(ids: shown.map(\.id)))
                }
                await Task.yield()
                restored = true
            }
        }
        .onChange(of: unavailableGenre, initial: true) { _, missing in
            if let missing, model.genre == missing { model.genre = nil }
        }
    }

    @ViewBuilder private var empty: some View {
        if searchingNow && preview != nil {
            Color.clear
        } else if searchingNow {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else if store.catalog.tracks.isEmpty { Welcome() }
        else {
            VStack(spacing: 12) {
                Text(page.playlistID != nil && !model.filter.isEmpty ? L("no.tracks.found") : emptyTitle)
                    .font(.system(size: 21, weight: .bold))
                Text(emptyHint)
                    .multilineTextAlignment(.center).foregroundStyle(Color.muted)
                if page != .tracks { Chip(title: L("all.tracks"), active: true) { store.go(.tracks) }.padding(.top, 6) }
            }.frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }
}
