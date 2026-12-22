import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI
import WelcomeFeature

package struct CollectionView<Supplement: View>: View {
    private let colors: (Color, Color)
    private let emptyTitle: String
    private let emptyHint: String
    private let supplement: (CGFloat) -> Supplement

    package init(page: Page, colors: (Color, Color), emptyTitle: String = "Треки не найдены",
                 emptyHint: String = "Попробуйте другой запрос или фильтр.",
                 @ViewBuilder footer: @escaping (CGFloat) -> Supplement = { _ in EmptyView() }) {
        self.page = page
        self.colors = colors
        self.emptyTitle = emptyTitle
        self.emptyHint = emptyHint
        searchResults = []
        searchRevision = nil
        searchingNow = false
        supplement = footer
    }

    package init(results: [Track], revision: UUID, loading: Bool, @ViewBuilder header: @escaping () -> Supplement) {
        page = .search
        searchResults = results
        searchRevision = revision
        searchingNow = loading
        colors = (.clear, .clear)
        emptyTitle = "Треки не найдены"
        emptyHint = "Попробуйте другой запрос или фильтр."
        supplement = { _ in header() }
    }

    private let searchResults: [Track]
    private let searchRevision: UUID?
    private let searchingNow: Bool
    @State private var model = CollectionViewModel()
    @Environment(Store.self) var store
    let page: Page
    @State private var scrollPosition = ScrollPosition()
    @State private var tracksExpanded = false
    @State private var searching = false
    @FocusState private var focused: Bool
    private struct TableVersion: Equatable {
        let key: CollectionViewModel.Key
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
            } else {
                ProgressView()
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
                                           sort: $model.sort, filter: $model.filter, searching: $searching, focused: $focused)
                        if !page.isArtist && !page.isAlbum && content.showsGenres {
                            HStack(spacing: 8) {
                                if content.activeGenre != nil {
                                    Glyph("xmark", "Все жанры", size: 14, background: .raised) { model.genre = nil }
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
                            Text("Треки").font(.riffHeading).padding(.top, 8).padding(.bottom, 16)
                        } else if !shown.isEmpty {
                            TrackHeader(width: width, page: page)
                        }
                        if shown.isEmpty { empty }
                        if !shown.isEmpty {
                            let count = collapsible && !tracksExpanded ? previewCount : shown.count
                            let list = playlist
                            ReusableTable(version: TableVersion(key: key, width: width), count: count,
                                          height: 56, embedded: true) { index in
                                let track = shown[index]
                                SongRow(track: track, position: index, width: width, page: page, playlist: list,
                                        count: stats.perTrack[track.id]?.times ?? 0) {
                                    store.player.play(shown, at: index)
                                }.id(track.id)
                            }.frame(height: CGFloat(count) * 56)
                        }
                        if collapsible {
                            Button(tracksExpanded ? "Свернуть" : "Ещё") {
                                if tracksExpanded { scrollPosition.scrollTo(edge: .top) }
                                tracksExpanded.toggle()
                            }
                            .buttonStyle(.plain).handCursor()
                            .font(.riffBold)
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                        }
                        if page != .search && !items.isEmpty { supplement(width - 32) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        if page != .search {
                            LinearGradient(colors: [colors.1.opacity(0.62), .paneRI], startPoint: .top, endPoint: .bottom)
                                .frame(height: 190)
                        }
                    }
                }
            }
            .scrollPosition($scrollPosition)
        }
        .onChange(of: unavailableGenre, initial: true) { _, missing in
            if let missing, model.genre == missing { model.genre = nil }
        }
    }

    @ViewBuilder private var empty: some View {
        if searchingNow {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else if store.catalog.tracks.isEmpty { Welcome() }
        else {
            VStack(spacing: 12) {
                Text(page.playlistID != nil && !model.filter.isEmpty ? "Треки не найдены" : emptyTitle)
                    .font(.system(size: 21, weight: .bold))
                Text(emptyHint)
                    .multilineTextAlignment(.center).foregroundStyle(Color.muted)
                if page != .tracks { Chip(title: "Все треки", active: true) { store.go(.tracks) }.padding(.top, 6) }
            }.frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }
}
