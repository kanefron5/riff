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

    private var playlist: Playlist? {
        store.catalog.playlists.first { $0.id == page.playlistID }
    }

    var body: some View {
        let c = store.catalog
        let stats = page == .replays || page.isArtist ? HistoryStats(store.listens) : HistoryStats([])
        let items = page == .search ? searchResults : c.playbackItems(page, stats: stats)
        let content = CollectionContent(items: items, page: page, genre: genre, filter: filter, sort: sort)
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
                        // Keep the preview mounted when collapsing from the bottom of a long list.
                        if collapsible {
                            VStack(spacing: 0) {
                                trackRows(shown, indices: 0..<previewCount, width: width, stats: stats)
                            }
                        }
                        if !collapsible || tracksExpanded {
                            LazyVStack(spacing: 0) {
                                trackRows(shown, indices: previewCount..<shown.count, width: width, stats: stats)
                            }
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
                searchingNow = false
            }
        }
    }

    private func trackRows(_ tracks: [Track], indices: Range<Int>, width: CGFloat, stats: HistoryStats) -> some View {
        ForEach(Array(zip(indices, tracks[indices])), id: \.1.id) { index, track in
            SongRow(track: track, position: index, width: width, page: page, playlist: playlist,
                    count: stats.perTrack[track.id]?.times ?? 0) {
                store.player.play(tracks, at: index)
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
