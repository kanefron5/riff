import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

struct SidebarKey: Equatable {
    let revision: UUID
    let albumArtistsOnly: Bool
    let filter: Page?
    let query: String
    let sortByName: Bool
    let hasHistory: Bool
}

package struct Sidebar: View {
    package init(compact: Bool) { self.compact = compact }

    @Environment(Store.self) var store
    @State private var cache = ListCache<SidebarKey, [Page]>()
    let compact: Bool
    @State private var filter: Page? = nil
    @State private var sortByName = false
    @State private var searching = false
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var hovering = false
    @State private var toEnd = false

    package var body: some View {
        let catalog = store.catalog
        let key = SidebarKey(revision: catalog.revision, albumArtistsOnly: catalog.albumArtistsOnly,
                             filter: filter, query: searching ? query : "", sortByName: sortByName,
                             hasHistory: !store.listens.isEmpty)
        let pages = cache.value(for: key) {
            catalog.sidebarPages(filter: key.filter, query: key.query, sortByName: key.sortByName,
                                 hasHistory: key.hasHistory)
        }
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
                filters
                searchAndSort
            }
            if store.libraryLaunchState != .loaded {
                if !compact && store.libraryLaunchState == .loading {
                    RiffProgressLabel("Загружаем медиатеку").padding(20)
                }
                Spacer()
            } else if pages.isEmpty || (!compact && catalog.tracks.isEmpty && query.isEmpty) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(pages) { page in
                            SidebarEntry(page: page, compact: compact)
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
                            }.padding(RiffLayout.panelInset).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.riffSurface, in: RoundedRectangle(cornerRadius: RiffLayout.panelRadius)).padding(.top, 14)
                        } else if pages.isEmpty && !compact {
                            Text("Ничего не найдено").foregroundStyle(Color.muted).padding(.vertical, 16)
                        }
                    }.padding(.horizontal, 8).padding(.bottom, 12)
                }
            } else {
                ReusableTable(version: key, count: pages.count, height: compact ? 56 : 64, bottomInset: 12) { index in
                    SidebarEntry(page: pages[index], compact: compact).id(pages[index]).padding(.horizontal, 8)
                }
            }
        }.frame(maxHeight: .infinity).onHover { hovering = $0 }
    }

    private var filters: some View {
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
    }

    private func closeSearch() {
        searching = false
        query = ""
    }

    private var searchAndSort: some View {
        HStack(spacing: 6) {
            if searching {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                TextField("В медиатеке", text: $query).textFieldStyle(.plain).focused($focused)
                    .onExitCommand { closeSearch() }
                Glyph("xmark", "Скрыть поиск", size: 13) { closeSearch() }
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

    private var plus: some View {
        Menu {
            Button("Создать плейлист…") { store.dialog = .newPlaylist([]) }
            Button("Добавить папку…") { store.pickFolder() }
            Button("Настройки") { store.go(.settings) }
        } label: {
            Image(systemName: "plus").icon(17).frame(width: 36, height: 36)
                .foregroundStyle(Color.muted).background(Color.raised, in: Circle())
        }.riffMenu().help("Добавить в медиатеку")
    }
}

private struct SidebarEntry: View {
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
        let title = store.catalog.title(page)
        Button { store.go(page) } label: {
            HStack(spacing: 12) {
                Cover(page: page, size: 48)
                if !compact {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.riffLead)
                            .foregroundStyle((page == .favorites) ? Color.greenRI : .white)
                        HStack(spacing: 4) {
                            if page == .favorites { Image(systemName: "pin.fill").font(.riffCaption).rotationEffect(.degrees(42)).foregroundStyle(Color.greenRI) }
                            Text(subtitle).foregroundStyle(Color.muted)
                        }.font(.riffBody)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }
            }.padding(compact ? 4 : 8).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .modifier(CollectionHover(page: page, inset: compact ? 4 : 8))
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
