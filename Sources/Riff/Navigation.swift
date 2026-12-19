import SwiftUI

struct TopBar: View {
    @Environment(Store.self) var store
    @FocusState private var searching: Bool
    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            HStack(spacing: 0) {
                Color.clear.frame(width: 92)
                Glyph("chevron.left", "Назад", size: 20) { store.goBack() }.disabled(store.back.isEmpty)
                Glyph("chevron.right", "Вперёд", size: 20) { store.goForward() }.disabled(store.forward.isEmpty)
                Spacer(minLength: 4)
                Button { store.go(.home); searching = false } label: {
                    Image(systemName: store.page == .home ? "house.fill" : "house")
                        .icon(21, weight: .semibold).foregroundStyle(store.page == .home ? .white : Color.muted)
                        .frame(width: 48, height: 48)
                }.buttonStyle(HoverButton(base: .raised, radius: 24)).help("Главная")
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").icon(21).foregroundStyle(searching ? .white : Color.muted)
                    TextField("Что хочешь включить?", text: $store.query)
                        .textFieldStyle(.plain).font(.system(size: 16)).focused($searching)
                        .onChange(of: store.query) { _, value in
                            if !value.isEmpty { store.go(.search) }
                        }
                        .onSubmit { store.go(.search); searching = false }
                        .onExitCommand { store.query = ""; searching = false; if store.page == .search { store.goBack() } }
                    if !store.query.isEmpty {
                        Glyph("xmark", "Очистить", side: 24) { store.query = ""; searching = true }
                    }
                    Color.muted.opacity(0.65).frame(width: 1, height: 24)
                    Glyph("tray.full", "Все треки", size: 19, side: 26, active: store.page == .tracks) {
                        searching = false; store.go(.tracks)
                    }
                }
                .padding(.leading, 13).padding(.trailing, 14)
                .frame(width: min(475, geo.size.width * 0.428), height: 48)
                .background(Color.raised, in: Capsule())
                .overlay(Capsule().stroke(searching ? Color.white : .clear, lineWidth: 2))
                .padding(.leading, 8)
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Glyph("chart.bar.xaxis", "История и статистика", size: 17, active: store.page == .history) { store.go(.history) }
                    Glyph("gearshape", "Настройки",
                          size: 18, active: store.page == .settings) { store.go(.settings) }
                        .overlay(alignment: .topTrailing) {
                            if store.sources.contains(where: { !$0.online }) {
                                Circle().fill(.orange).frame(width: 7, height: 7).padding(2)
                            } else if !store.scans.isEmpty {
                                Circle().fill(Color.greenRI).frame(width: 7, height: 7).padding(2)
                            }
                        }
                    Menu {
                        Button("Настройки") { store.go(.settings) }
                        Button("Добавить папку…") { store.pickFolder() }
                        Button("Обновить все папки") { store.scanAll() }.disabled(store.sources.allSatisfy { !$0.online })
                        Divider()
                        Button("Статистика прослушивания") { store.go(.history) }
                        Button("На повторе") { store.go(.replays) }
                    } label: {
                        Text(store.account.prefix(1).uppercased()).font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 32, height: 32).background(Color(hex: 0xb7d8c6), in: Circle())
                            .frame(width: 48, height: 48).background(Color.raised, in: Circle())
                    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(store.account)
                }.padding(.trailing, 8).frame(width: 156, alignment: .trailing)
            }.frame(height: 64)
        }
        .onChange(of: searching) { _, value in if value && !store.query.isEmpty { store.go(.search) } }
        .onChange(of: store.searchFocus) { _, _ in searching = true; store.go(.search) }
        .onChange(of: store.page) { _, page in if page != .search { searching = false } }
    }
}

struct Sidebar: View {
    @Environment(Store.self) var store
    let compact: Bool
    @State private var filter: Page? = nil
    @State private var sortByName = false
    @State private var searching = false
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var hovering = false
    @State private var toEnd = false

    private var pages: [Page] {
        let c = store.catalog
        var entries = [Page]()
        if filter == nil || filter == .playlists {
            entries += [.favorites, .tracks] + c.playlists.map { .playlist($0.id) }
            if !store.listens.isEmpty { entries.append(.replays) }
        }
        if filter == nil || filter == .artists { entries += c.artistNames.map { .artist($0) } }
        if filter == nil || filter == .albums { entries += c.albumKeys.map { .album($0) } }
        if searching && !query.isEmpty { entries = entries.filter { c.title($0).localizedStandardContains(query) } }
        if sortByName {
            entries.sort { c.title($0).localizedStandardCompare(c.title($1)) == .orderedAscending }
        }
        return entries
    }
    var body: some View {
        VStack(spacing: 0) {
            if compact {
                Glyph("sidebar.left", "Развернуть медиатеку", size: 20, side: 48) {
                    store.collapsed = false
                    if store.panel != nil { store.panel = nil }
                }.padding(.top, 8)
                plus.padding(.vertical, 6)
            } else {
                HStack(spacing: 8) {
                    Button { store.collapsed = true } label: {
                        HStack(spacing: 9) {
                            if hovering { Image(systemName: "sidebar.left").foregroundStyle(Color.muted) }
                            Text("Моя медиатека").font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }.help("Свернуть медиатеку")
                    Spacer(minLength: 0)
                    plus
                    Glyph(store.wide ? "arrow.down.backward.and.arrow.up.forward.square" : "arrow.up.right.and.arrow.down.left",
                          "Изменить ширину", size: 14) {
                        store.wide.toggle()
                        if store.wide { store.panel = nil }
                    }
                }
                .frame(height: 67).padding(.leading, 20).padding(.trailing, 16)
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if filter != nil { Glyph("xmark", "Сбросить фильтр", size: 14, background: .raised) { filter = nil } }
                            ForEach([Page.playlists, .albums, .artists]) { p in
                                Chip(title: p.name, active: filter == p) { filter = filter == p ? nil : p }.id(p)
                            }
                        }.padding(.horizontal, 16)
                    }.scrollIndicators(.hidden).frame(height: 32)
                        .overlay(alignment: toEnd ? .leading : .trailing) {
                            if !store.wide || filter != nil {
                                Glyph(toEnd ? "chevron.left" : "chevron.right", "Прокрутить", size: 15, background: .raised) {
                                    toEnd.toggle()
                                    withAnimation { reader.scrollTo(toEnd ? Page.artists : Page.playlists, anchor: toEnd ? .trailing : .leading) }
                                }
                                .padding(.horizontal, 16)
                                .background(LinearGradient(colors: [.clear, .paneRI, .paneRI],
                                    startPoint: toEnd ? .trailing : .leading, endPoint: toEnd ? .leading : .trailing))
                            }
                        }
                }
                HStack(spacing: 6) {
                    if searching {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                        TextField("В медиатеке", text: $query).textFieldStyle(.plain).focused($focused)
                            .onExitCommand { searching = false; query = "" }
                        Glyph("xmark", "Скрыть поиск", size: 13) { searching = false; query = "" }
                    } else {
                        Glyph("magnifyingglass", "Найти в медиатеке") { searching = true; focused = true }
                        Spacer()
                        Button { sortByName.toggle() } label: {
                            HStack(spacing: 8) {
                                Text(sortByName ? "По алфавиту" : "Недавние")
                                Image(systemName: sortByName ? "textformat.abc" : "list.bullet")
                            }.foregroundStyle(Color.muted)
                        }.help("Изменить сортировку")
                    }
                }.padding(.horizontal, 16).padding(.trailing, 8).frame(height: 58)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(pages) { page in
                        Entry(page: page, compact: compact)
                    }
                    if !compact && store.catalog.tracks.isEmpty && query.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(store.sources.isEmpty ? "Музыка с диска" : "Папки с музыкой").font(.system(size: 15, weight: .bold))
                            Text(store.sources.isEmpty ? "Добавьте папку на Mac или USB-диске." : "Проверьте подключение и статус сканирования.")
                                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                            Button {
                                if store.sources.isEmpty { store.pickFolder() } else { store.go(.settings) }
                            } label: {
                                Text(store.sources.isEmpty ? "Добавить папку" : "Открыть папки")
                                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                                    .padding(.horizontal, 15).frame(height: 33).background(.white, in: Capsule())
                            }.padding(.top, 4)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: 0x242424), in: RoundedRectangle(cornerRadius: 8)).padding(.top, 14)
                    } else if pages.isEmpty && !compact {
                        Text("Ничего не найдено").foregroundStyle(Color.muted).padding(.vertical, 16)
                    }
                }.padding(.horizontal, 8).padding(.bottom, 12)
            }
        }.frame(maxHeight: .infinity).onHover { hovering = $0 }
    }

    var plus: some View {
        Menu {
            Button("Создать плейлист…") { store.dialog = .newPlaylist([]) }
            Button("Добавить папку…") { store.pickFolder() }
            Button("Настройки") { store.go(.settings) }
        } label: {
            Image(systemName: "plus").icon(17).frame(width: 36, height: 36)
                .foregroundStyle(Color.muted).background(Color.raised, in: Circle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Добавить в медиатеку")
    }
}

struct Entry: View {
    @Environment(Store.self) var store
    let page: Page
    let compact: Bool
    var subtitle: String {
        switch page {
        case .tracks: return trackCount(store.catalog.tracks.count)
        case .favorites, .playlist: return "Плейлист • " + store.account
        case .replays: return "Плейлист • Для вас"
        case .album(let key): return "Альбом • " + (store.catalog.albums[key]?.first?.creditedArtist ?? "")
        default: return page.kind
        }
    }

    var body: some View {
        let isSelected = store.page == page
        let title = store.catalog.title(page)
        Button { store.go(page) } label: {
            HStack(spacing: 12) {
                Cover(page: page, size: 48)
                if !compact {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.system(size: 16))
                            .foregroundStyle((page == .favorites || isSelected) ? Color.greenRI : .white)
                        HStack(spacing: 4) {
                            if page == .favorites { Image(systemName: "pin.fill").font(.system(size: 12)).rotationEffect(.degrees(42)).foregroundStyle(Color.greenRI) }
                            Text(subtitle).foregroundStyle(Color.muted)
                        }.font(.system(size: 14))
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }
            }.padding(compact ? 4 : 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(HoverButton(base: isSelected ? .white.opacity(0.075) : .clear))
        .help(title)
        .contextMenu {
            if let id = page.playlistID, let list = store.catalog.playlists.first(where: { $0.id == id }) {
                PlaylistActions(list: list)
            } else {
                Button("Открыть") { store.go(page) }
            }
        }
    }
}

struct PlaylistActions: View {
    @Environment(Store.self) var store
    var list: Playlist
    var body: some View {
        Button("Переименовать…") { store.dialog = .rename(list) }
        Button("Удалить плейлист…", role: .destructive) { store.dialog = .delete(list) }
    }
}
