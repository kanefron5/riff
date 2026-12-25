import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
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
                Glyph("sidebar.left", L("expand.library"), size: 20, side: 48) {
                    store.collapsed = false
                    if store.panel != nil { store.panel = nil }
                }.padding(.top, 8)
                plus.padding(.vertical, 6)
            } else {
                HStack(spacing: 8) {
                    Button { store.collapsed = true } label: {
                        HStack(spacing: 9) {
                            if hovering { Image(systemName: "sidebar.left").foregroundStyle(Color.muted) }
                            Text(L("my.library")).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }.help(L("collapse.library"))
                    Spacer(minLength: 0)
                    plus
                    Glyph(store.wide ? "arrow.down.backward.and.arrow.up.forward.square" : "arrow.up.right.and.arrow.down.left",
                          L("change.width"), size: 14) {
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
                    RiffvelioProgressLabel(L("loading.library"))
                        .padding(20)
                        .frame(maxHeight: .infinity)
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
                                Text(store.sources.isEmpty ? L("music.from.disk") : L("music.folders")).font(.system(size: 15, weight: .bold))
                                Text(store.sources.isEmpty ? L("add.a.folder.on.your") : L("check.the.connection.and.scan"))
                                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                                Button {
                                    if store.sources.isEmpty { store.pickFolder() } else { store.go(.settings) }
                                } label: {
                                    Text(store.sources.isEmpty ? L("library.addFolder.action") : L("open.folders"))
                                        .font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                                        .padding(.horizontal, 15).frame(height: 33).background(.white, in: Capsule())
                                }.padding(.top, 4)
                            }.padding(RiffvelioLayout.panelInset).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.riffvelioSurface, in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius)).padding(.top, 14)
                        } else if pages.isEmpty && !compact {
                            Text(L("nothing.found")).foregroundStyle(Color.muted).padding(.vertical, 16)
                        }
                    }.padding(.horizontal, 8).padding(.bottom, 12)
                }
            } else {
                ReusableTable(version: key, count: pages.count, height: compact ? 56 : 64, bottomInset: 12) { index in
                    SidebarEntry(page: pages[index], compact: compact).id(pages[index]).padding(.horizontal, 8)
                }
            }
        }.frame(maxHeight: .infinity).riffvelioHover { hovering = $0 }
    }

    private var filters: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if filter != nil { Glyph("xmark", L("reset.filter"), size: 14, background: .raised) { filter = nil } }
                    ForEach([Page.playlists, .albums, .artists]) { p in
                        Chip(title: p.name, active: filter == p) { filter = filter == p ? nil : p }.id(p)
                    }
                }.padding(.horizontal, 16)
            }.scrollIndicators(.hidden).frame(height: 32)
                .overlay(alignment: toEnd ? .leading : .trailing) {
                    if !store.wide || filter != nil {
                        Glyph(toEnd ? "chevron.left" : "chevron.right", L("scroll"), size: 15, background: .raised) {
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
                TextField(L("in.the.library"), text: $query).textFieldStyle(.plain).focused($focused)
                    .onExitCommand { closeSearch() }
                Glyph("xmark", L("hide.search"), size: 13) { closeSearch() }
            } else {
                Glyph("magnifyingglass", L("find.in.library")) { searching = true; focused = true }
                Spacer()
                Button { sortByName.toggle() } label: {
                    HStack(spacing: 8) {
                        Text(sortByName ? L("alphabetical") : L("recent"))
                        Image(systemName: sortByName ? "textformat.abc" : "list.bullet")
                    }.foregroundStyle(Color.muted)
                }.help(L("change.sorting"))
            }
        }.padding(.horizontal, 16).padding(.trailing, 8).frame(height: 58)
    }

    private var plus: some View {
        Menu {
            Button(L("create.playlist")) { store.dialog = .newPlaylist([]) }
            Button(L("library.addFolder.menu")) { store.pickFolder() }
            Button(L("settings.title")) { store.go(.settings) }
        } label: {
            Image(systemName: "plus").icon(17).frame(width: 36, height: 36)
                .foregroundStyle(Color.muted).background(Color.raised, in: Circle())
        }.riffvelioMenu().help(L("add.to.library"))
    }
}

private struct SidebarEntry: View {
    @Environment(Store.self) var store
    let page: Page
    let compact: Bool
    var subtitle: String {
        switch page {
        case .tracks: return trackCount(store.catalog.tracks.count)
        case .favorites, .playlist: return L("playlist.type.prefix") + store.account
        case .replays: return L("playlist.for.you")
        case .album(let key): return L("catalog.album.prefix") + (store.catalog.albums[key]?.first?.creditedArtist ?? "")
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
                        Text(title).font(.riffvelioLead)
                            .foregroundStyle((page == .favorites) ? Color.riffvelioAccent : .riffvelioText)
                        HStack(spacing: 4) {
                            if page == .favorites { Image(systemName: "pin.fill").font(.riffvelioCaption).rotationEffect(.degrees(42)).foregroundStyle(Color.riffvelioAccent) }
                            Text(subtitle).foregroundStyle(Color.muted)
                        }.font(.riffvelioBody)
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
                Button(L("open")) { store.go(page) }
            }
        }
    }
}
