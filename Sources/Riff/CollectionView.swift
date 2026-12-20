import SwiftUI

private enum SortOrder: String, CaseIterable {
    case original = "По умолчанию"
    case title = "По названию"
    case artist = "По исполнителю"
    case album = "По альбому"
    case duration = "По длительности"
    case added = "По дате добавления"
    func sort(_ input: [Track]) -> [Track] {
        switch self {
        case .original: return input
        case .title: return input.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return input.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .album: return input.sorted { a,b in
            a.albumKey == b.albumKey ? Track.albumOrder(a,b) : a.album.localizedStandardCompare(b.album) == .orderedAscending
        }
        case .duration: return input.sorted { $0.duration < $1.duration }
        case .added: return input.sorted { $0.added > $1.added }
        }
    }
}

struct CollectionView: View {
    @Environment(Store.self) var store
    let page: Page
    @State private var scrollPosition = ScrollPosition()
    @State private var tracksExpanded = false
    @State private var genre: String?
    @State private var sort = SortOrder.original
    @State private var searching = false
    @State private var filter = ""
    @FocusState private var focused: Bool
    @State private var searchResults = [Track]()
    @State private var searchingNow = false

    private var playlist: Playlist? {
        store.catalog.playlists.first { $0.id == page.playlistID }
    }

    private var sortTitle: String {
        if sort == .original {
            if page == .favorites || page == .tracks { return "По дате добавления" }
            if playlist != nil { return "Порядок плейлиста" }
            if page.isAlbum { return "По номеру трека" }
        }
        return sort.rawValue
    }

    private var scheme: (Color, Color) {
        switch page {
        case .favorites: return (Color(hex: 0x503b9c), Color(hex: 0x271c4b))
        case .replays: return (Color(hex: 0x9a395a), Color(hex: 0x41182a))
        case .artist: return (Color(hex: 0x545454), Color(hex: 0x282828))
        case .tracks: return (Color(hex: 0x227666), Color(hex: 0x123830))
        case .album: return (Color(hex: 0x504552), Color(hex: 0x282029))
        default: return (Color(hex: 0x46516f), Color(hex: 0x202534))
        }
    }

    var body: some View {
        let c = store.catalog
        let stats = page == .replays || page.isArtist ? HistoryStats(store.listens) : HistoryStats([])
        let items = page == .replays ? stats.topIDs.compactMap { c.byID[$0] } : page == .search ? searchResults : c.items(page)
        let genres = Set(items.map(\.genre).filter { !$0.isEmpty }).sorted()
        let shown = sort.sort(items.filter { t in
            (genre == nil || t.genre == genre) && (filter.isEmpty ||
                (t.title + " " + t.artist + " " + t.album).localizedStandardContains(filter))
        })
        let previewLimit = 5
        let collapsible = page.isArtist && filter.isEmpty && shown.count > previewLimit
        let previewCount = collapsible ? previewLimit : 0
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
                        hero(items: items, stats: stats, size: artworkSize)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        controls(tracks: shown, width: width)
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
                            Text("Треки").font(.system(size: 24, weight: .bold)).padding(.top, 8).padding(.bottom, 16)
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
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                        }
                        if case .artist(let name) = page, !items.isEmpty {
                            Text("Альбомы").font(.system(size: 24, weight: .bold))
                                .padding(.top, 30).padding(.bottom, 16)
                            CatalogGrid(pages: c.albumsForArtist(name), width: width - 32, discography: true)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        if page != .search {
                            LinearGradient(colors: [scheme.1.opacity(0.62), .paneRI], startPoint: .top, endPoint: .bottom)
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
            let query = store.query
            try? await Task.sleep(for: .milliseconds(130))
            if Task.isCancelled { return }
            let matches = await Task.detached(priority: .userInitiated) { c.matches(query) }.value
            if !Task.isCancelled { searchResults = matches; searchingNow = false }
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
        let text = store.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = store.catalog
        if !text.isEmpty {
            let artist = c.artistNames.filter { $0.localizedStandardContains(text) }.prefix(5).map { Page.artist($0) }
            let album = c.albumKeys.filter { c.title(.album($0)).localizedStandardContains(text) }.prefix(5).map { Page.album($0) }
            let lists = c.playlists.filter { $0.name.localizedStandardContains(text) }.prefix(5).map { Page.playlist($0.id) }
            if !(artist + album + lists).isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(artist + album + lists) { p in
                            QuickLink(page: p).frame(width: 175).help(p.kind)
                        }
                    }
                }.scrollIndicators(.hidden).padding(.horizontal, 20).padding(.top, 16)
            }
        }
    }

    func hero(items: [Track], stats: HistoryStats, size: CGFloat) -> some View {
        let c = store.catalog
        let count = trackCount(items.count)
        let time = durationText(items.reduce(0) { $0 + $1.duration })
        return HStack(alignment: .bottom, spacing: 16) {
            Cover(page: page, size: size).shadow(color: .black.opacity(0.34), radius: 25, y: 7)
            VStack(alignment: .leading, spacing: 9) {
                if !page.isArtist { Text(page.kind).font(.system(size: 14, weight: .medium)) }
                Text(c.title(page))
                    .font(.system(size: page.isArtist ? min(76, size * 0.47) : min(66, size * 0.36), weight: .heavy))
                    .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.35)
                    .help(c.title(page))
                if page.isArtist {
                    Label("В вашей медиатеке", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.white, Color(hex: 0xbcefc9)).font(.system(size: 14, weight: .bold))
                    let heard = items.reduce(0.0) { $0 + (stats.perTrack[$1.id]?.seconds ?? 0) }
                    Text(heard > 0 ? "\(count) • прослушано \(durationText(heard))" : "\(count) • \(time)")
                        .font(.system(size: 16)).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    HStack(spacing: 5) {
                        if page.isAlbum, let first = items.first {
                            let name = first.creditedArtist
                            if !c.items(.artist(name)).isEmpty { ArtistLink(name: name, color: .white).fontWeight(.bold) }
                            else { Text(name).bold() }
                            if first.year > 0 { Text("• \(first.year.formatted(.number.grouping(.never)))") }
                        } else {
                            Text(store.account.prefix(1).uppercased()).font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 24, height: 24).background(Color(hex: 0xb7d8c6), in: Circle())
                            Text(store.account).bold()
                        }
                        Text("• \(count), \(time)").foregroundStyle(.white.opacity(0.68))
                    }.font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 2)
                }
            }.padding(.bottom, page.isArtist ? 6 : 0)
        }.padding(16).padding(.top, 27).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [scheme.0, scheme.1], startPoint: .top, endPoint: .bottom))
    }

    func controls(tracks: [Track], width: CGFloat) -> some View {
        let current = tracks.contains { $0.id == store.currentID }
        return HStack(spacing: width > 550 ? 14 : 6) {
            PlayButton(playing: current && store.isPlaying) {
                if current { store.player.toggle() }
                else { store.player.play(tracks, at: store.player.shuffled ? tracks.indices.randomElement() ?? 0 : 0) }
            }.disabled(tracks.isEmpty)
            ShuffleButton(player: store.player)
            if let playlist {
                Menu { PlaylistActions(list: playlist) } label: {
                    Image(systemName: "ellipsis").icon(23, weight: .bold).foregroundStyle(Color.muted)
                }.menuStyle(.button).handCursor().buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            } else if page == .tracks {
                Glyph("folder.badge.plus", "Добавить папку", size: 23) { store.pickFolder() }
            } else if !tracks.isEmpty {
                Menu {
                    Button("Новый плейлист…") { store.dialog = .newPlaylist(tracks.map(\.id)) }
                    Divider()
                    ForEach(store.catalog.playlists) { list in
                        Button(list.name) { store.append(tracks, to: list) }
                    }
                } label: {
                    Image(systemName: "plus.circle").icon(25).foregroundStyle(Color.muted)
                }.menuStyle(.button).handCursor().buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Добавить список в плейлист")
            }
            Spacer(minLength: 0)
            if page != .search {
                if searching {
                    TextField("Найти трек", text: $filter).textFieldStyle(.plain).focused($focused)
                        .padding(8).background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                        .frame(maxWidth: 180).onExitCommand { searching = false; filter = "" }
                }
                Glyph(searching ? "xmark" : "magnifyingglass", "Поиск в списке", size: 15) {
                    searching.toggle(); focused = searching
                    if !searching { filter = "" }
                }
            }
            Menu {
                Picker("Порядок", selection: $sort) {
                    ForEach(SortOrder.allCases, id: \.self) { order in Text(order.rawValue).tag(order) }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 8) {
                    if !searching && width > 485 { Text(sortTitle).lineLimit(1) }
                    Image(systemName: "list.bullet").icon(15)
                }.foregroundStyle(Color.muted)
            }.menuStyle(.button).handCursor().buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Сортировка").padding(.trailing, 10)
        }.frame(height: 89)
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

struct ShuffleButton: View {
    @ObservedObject var player: Player
    var body: some View {
        Glyph("shuffle", "Перемешать", size: 25, side: 38, active: player.shuffled) { player.toggleShuffle() }
    }
}

private struct TrackHeader: View {
    let width: CGFloat
    let page: Page
    var body: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: 48)
            Text("Название").frame(maxWidth: .infinity, alignment: .leading)
            if !page.isAlbum && width > 510 {
                Text(page == .replays ? "Запуски" : "Альбом").frame(width: width*0.25, alignment: .leading)
            }
            Color.clear.frame(width: 30)
            Image(systemName: "clock").icon(15).frame(width: 54, alignment: .trailing)
            Color.clear.frame(width: 39)
        }.foregroundStyle(Color.muted).frame(height: 33)
            .overlay(alignment: .bottom) { Color.white.opacity(0.12).frame(height: 1) }.padding(.bottom, 9)
    }
}

struct SongRow: View {
    @Environment(Store.self) var store
    let track: Track
    let position: Int
    let width: CGFloat
    let page: Page
    let playlist: Playlist?
    let count: Int
    let play: () -> Void
    @State private var hovered = false
    var body: some View {
        let current = store.currentID == track.id
        let offline = store.offline(track)
        let running = current && store.isPlaying
        HStack(spacing: 0) {
            Button { current ? store.player.toggle() : play() } label: {
                Group {
                    if hovered { Image(systemName: running ? "pause.fill" : "play.fill") }
                    else if offline { Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 14)) }
                    else if running { Image(systemName: "waveform") }
                    else { Text(String(position+1)).monospacedDigit() }
                }.font(.system(size: 16)).frame(width: 48, height: 56).contentShape(Rectangle())
                    .foregroundStyle(current ? Color.greenRI : hovered ? .white : .muted)
            }.help(offline ? "Ожидание подключения диска" : running ? "Пауза" : "Воспроизвести")
            HStack(spacing: 12) {
                if !page.isAlbum {
                    Art(key: track.artwork, size: 40)
                        .overlay(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(hovered ? 0.24 : 0)))
                        .handCursor().onTapGesture { play() }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Button(action: play) {
                        Text(track.title).font(.system(size: 16)).lineLimit(1)
                            .foregroundStyle(current ? Color.greenRI : .white)
                    }.help(track.title)
                    ArtistLine(track: track, color: hovered ? .white : .muted).font(.system(size: 14))
                }
            }.padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .leading)
            if !page.isAlbum && width > 510 {
                Group {
                    if page.isArtist || page == .replays { Text(count.formatted()).monospacedDigit().help("Запуски на этом Mac") }
                    else {
                        Button { store.go(.album(track.albumKey)) } label: { Text(track.album).lineLimit(1) }.help(track.album)
                    }
                }.foregroundStyle(hovered ? .white : Color.muted).padding(.trailing, 6)
                    .frame(width: width*0.25, alignment: .leading)
            }
            FavoriteButton(track: track).opacity(hovered || store.liked(track) ? 1 : 0).frame(width: 30)
            Text(clockText(track.duration)).monospacedDigit().foregroundStyle(Color.muted).lineLimit(1)
                .minimumScaleFactor(0.7).frame(width: 54, alignment: .trailing)
            Menu { TrackActions(track: track, playlist: playlist) } label: {
                Image(systemName: "ellipsis").icon(15, weight: .bold)
                    .frame(width: 39, height: 40).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .frame(width: 39, height: 40).contentShape(Rectangle()).handCursor()
                .opacity(hovered ? 1 : 0).help("Меню трека")
        }
        .frame(height: 56).contentShape(Rectangle())
        .background(hovered ? .white.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .opacity(offline ? 0.53 : 1)
        .onHover { hovered = $0 }
        .handCursor().onTapGesture(count: 2) { play() }
        .contextMenu { TrackActions(track: track, playlist: playlist) }
    }
}
