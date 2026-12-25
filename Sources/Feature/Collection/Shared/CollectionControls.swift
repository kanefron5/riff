import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioPlayback
import RiffvelioUI
import SwiftUI

struct CollectionControls: View {
    @Environment(Store.self) private var store
    let page: Page
    let playlist: Playlist?
    let tracks: [Track]
    let width: CGFloat
    @Binding var sort: TrackSortOrder
    @Binding var filter: String
    @Binding var searching: Bool
    @FocusState.Binding var focused: Bool

    private var sortTitle: String {
        if sort == .original {
            if page == .favorites || page == .tracks { return L("by.date.added") }
            if playlist != nil { return L("playlist.order") }
            if page.isAlbum { return L("by.track.number") }
        }
        return sort.title
    }

    var body: some View {
        HStack(spacing: width > 550 ? 14 : 6) {
            CollectionPlayControl(store: store, tracks: tracks).button()
            ShuffleButton(player: store.player)
            if let playlist {
                Menu { PlaylistActions(list: playlist) } label: {
                    Image(systemName: "ellipsis").icon(23, weight: .bold).foregroundStyle(Color.muted)
                }.riffvelioMenu()
            } else if page == .tracks {
                Glyph("folder.badge.plus", L("library.addFolder.action"), size: 23) { store.pickFolder() }
            } else if !tracks.isEmpty {
                Menu {
                    Button(L("playlist.new.menu")) { store.dialog = .newPlaylist(tracks.map(\.id)) }
                    Divider()
                    ForEach(store.catalog.playlists) { list in
                        Button(list.name) { store.append(tracks, to: list) }
                    }
                } label: {
                    Image(systemName: "plus.circle").icon(25).foregroundStyle(Color.muted)
                }.riffvelioMenu().help(L("add.list.to.playlist"))
            }
            Spacer(minLength: 0)
            if page != .search {
                if searching {
                    SearchField(L("find.track"), text: $filter, style: .compact, focus: $focused)
                        .frame(maxWidth: 180).onExitCommand { searching = false; filter = "" }
                }
                Glyph(searching ? "xmark" : "magnifyingglass", L("search.list"), size: 15) {
                    searching.toggle(); focused = searching
                    if !searching { filter = "" }
                }
            }
            Menu {
                Picker(L("order"), selection: $sort) {
                    ForEach(TrackSortOrder.allCases, id: \.self) { order in Text(order.title).tag(order) }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 8) {
                    if !searching && width > 485 { Text(sortTitle).lineLimit(1) }
                    Image(systemName: "list.bullet").icon(15)
                }.foregroundStyle(Color.muted)
            }.riffvelioMenu().help(L("sort")).padding(.trailing, 10)
        }.frame(height: 89)
    }
}

struct ShuffleButton: View {
    @ObservedObject var player: Player
    var body: some View {
        Glyph("shuffle", L("shuffle"), size: 25, side: 38, active: player.shuffled) { player.toggleShuffle() }
    }
}
