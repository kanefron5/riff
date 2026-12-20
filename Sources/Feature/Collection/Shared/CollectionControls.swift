import AppState
import MusicUI
import RiffDomain
import RiffPlayback
import RiffUI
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
            if page == .favorites || page == .tracks { return "По дате добавления" }
            if playlist != nil { return "Порядок плейлиста" }
            if page.isAlbum { return "По номеру трека" }
        }
        return sort.rawValue
    }

    var body: some View {
        let current = tracks.contains { $0.id == store.currentID }
        return HStack(spacing: width > 550 ? 14 : 6) {
            PlayButton(playing: current && store.isPlaying) {
                store.player.playOrToggle(tracks, current: current)
            }.disabled(tracks.isEmpty)
            ShuffleButton(player: store.player)
            if let playlist {
                Menu { PlaylistActions(list: playlist) } label: {
                    Image(systemName: "ellipsis").icon(23, weight: .bold).foregroundStyle(Color.muted)
                }.riffMenu()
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
                }.riffMenu().help("Добавить список в плейлист")
            }
            Spacer(minLength: 0)
            if page != .search {
                if searching {
                    SearchField("Найти трек", text: $filter, style: .compact, focus: $focused)
                        .frame(maxWidth: 180).onExitCommand { searching = false; filter = "" }
                }
                Glyph(searching ? "xmark" : "magnifyingglass", "Поиск в списке", size: 15) {
                    searching.toggle(); focused = searching
                    if !searching { filter = "" }
                }
            }
            Menu {
                Picker("Порядок", selection: $sort) {
                    ForEach(TrackSortOrder.allCases, id: \.self) { order in Text(order.rawValue).tag(order) }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 8) {
                    if !searching && width > 485 { Text(sortTitle).lineLimit(1) }
                    Image(systemName: "list.bullet").icon(15)
                }.foregroundStyle(Color.muted)
            }.riffMenu().help("Сортировка").padding(.trailing, 10)
        }.frame(height: 89)
    }
}

struct ShuffleButton: View {
    @ObservedObject var player: Player
    var body: some View {
        Glyph("shuffle", "Перемешать", size: 25, side: 38, active: player.shuffled) { player.toggleShuffle() }
    }
}
