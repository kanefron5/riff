import RiffUI
import SwiftUI

struct CollectionView: View {
    @Environment(Store.self) var store
    let page: Page
    @State private var scrollPosition = ScrollPosition()
    @State private var tracksExpanded = false
    @State private var genre: String?
    @State private var sort = TrackSortOrder.original
    @State private var searching = false
    @FocusState private var focused: Bool
    @State private var filter = ""
    @State private var searchResults = [Track]()
    @State private var searchingNow = false

    private struct Key: Equatable {
        let catalog: UUID
        let albumArtistsOnly: Bool
        let page: Page
        let history: UUID?
        let search: UUID
        let genre: String?
        let filter: String
        let sort: TrackSortOrder
    }

    private struct TableVersion: Equatable {
        let key: Key
        let width: CGFloat
    }

    @State private var searchRevision = UUID()
    @State private var cache = ListCache<Key, (HistoryStats, CollectionContent)>()

    private var playlist: Playlist? {
        store.catalog.playlists.first { $0.id == page.playlistID }
    }

    var body: some View {
        let c = store.catalog
        let key = Key(catalog: c.revision, albumArtistsOnly: c.albumArtistsOnly, page: page,
                      history: page == .replays || page.isArtist ? store.historyRevision : nil,
                      search: searchRevision, genre: genre, filter: filter, sort: sort)
        let (stats, content) = cache.value(for: key) {
            let stats = HistoryStats(key.history == nil ? [] : store.listens)
            let items = page == .search ? searchResults : c.playbackItems(page, stats: stats)
            return (stats, CollectionContent(items: items, page: page, genre: genre, filter: filter, sort: sort))
        }
        let items = content.items
        let shown = content.shown
        let genres = content.genres
        let previewCount = content.previewCount
        let collapsible = content.collapsible
        GeometryReader { geo in
            let width = geo.size.width
            let artworkSize = max(100, min(224, width * 0.214))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if page == .search {
                        Text(store.query.isEmpty ? "Поиск по медиатеке" : "Результаты поиска")
                            .font(.system(size: 28, weight: .bold)).padding(.horizontal, 20).padding(.top, 24)
                        searchMatches
                    } else {
                        CollectionHeader(page: page, content: content, stats: stats, size: artworkSize)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        CollectionControls(page: page, playlist: playlist, tracks: shown, width: width,
                                           sort: $sort, filter: $filter, searching: $searching, focused: $focused)
                        if !page.isArtist && !page.isAlbum && genres.count > 1 {
                            ScrollView(.horizontal) {
                                HStack(spacing: 8) {
                                    if genre != nil { Glyph("xmark", "Все жанры", size: 14, background: .raised) { genre = nil } }
                                    ForEach(genres, id: \.self) { tag in
                                        Chip(title: tag, active: genre == tag) { genre = genre == tag ? nil : tag }
                                    }
                                }
                            }.scrollIndicators(.hidden).padding(.top, 7).padding(.bottom, 11)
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
                        if case .artist(let name) = page, !items.isEmpty {
                            Text("Альбомы").font(.riffHeading)
                                .padding(.top, 30).padding(.bottom, 16)
                            CatalogGrid(pages: c.albumsForArtist(name), width: width - 32, discography: true)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        if page != .search {
                            LinearGradient(colors: [page.collectionColors.1.opacity(0.62), .paneRI], startPoint: .top, endPoint: .bottom)
                                .frame(height: 190)
                        }
                    }
                }
            }
            .scrollPosition($scrollPosition)
        }
        .task(id: page == .search ? store.query + c.revision.uuidString : "") {
            guard page == .search else { return }
            searchingNow = true
            if let matches = await c.searchTracks(store.query), !Task.isCancelled {
                searchResults = matches
                searchRevision = UUID()
                searchingNow = false
            }
        }
    }

    @ViewBuilder private var searchMatches: some View {
        let links = store.catalog.searchLinks(store.query)
        if !links.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(links) { p in
                        QuickLink(page: p).frame(width: 175).help(p.kind)
                    }
                }
            }.scrollIndicators(.hidden).padding(.horizontal, 20).padding(.top, 16)
        }
    }

    @ViewBuilder private var empty: some View {
        if searchingNow {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else if store.catalog.tracks.isEmpty { Welcome() }
        else {
            VStack(spacing: 12) {
                Text(page == .replays ? "Повторов пока нет" : page == .favorites ? "Здесь будут любимые треки" :
                    playlist != nil && filter.isEmpty ? "Плейлист пока пуст" : "Треки не найдены")
                    .font(.system(size: 21, weight: .bold))
                Text(page == .replays ? "Включите трек ещё раз, и он появится здесь." :
                        page == .favorites ? "Нажмите плюс рядом с названием трека." :
                        playlist != nil ? "Откройте меню трека и выберите «Добавить в плейлист»." : "Попробуйте другой запрос или фильтр.")
                    .multilineTextAlignment(.center).foregroundStyle(Color.muted)
                if page != .tracks { Chip(title: "Все треки", active: true) { store.go(.tracks) }.padding(.top, 6) }
            }.frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }
}
