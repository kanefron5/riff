import RiffLocalization
import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct TrackHeader: View {
    package init(width: CGFloat, page: Page) {
        self.width = width
        self.page = page
    }

    let width: CGFloat
    let page: Page
    package var body: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: 48)
            Text(L("title")).frame(maxWidth: .infinity, alignment: .leading)
            if !page.isAlbum && width > 510 {
                Text(page == .replays ? L("history.plays.title") : L("catalog.album.title")).frame(width: width*0.25, alignment: .leading)
            }
            Color.clear.frame(width: 30)
            Image(systemName: "clock").icon(15).frame(width: 54, alignment: .trailing)
            Color.clear.frame(width: 39)
        }.foregroundStyle(Color.muted).frame(height: 33)
            .overlay(alignment: .bottom) { Color.riffOverlay.opacity(0.12).frame(height: 1) }.padding(.bottom, 9)
    }
}

package struct SongRow: View {
    package init(track: Track,
                 position: Int,
                 width: CGFloat,
                 page: Page,
                 playlist: Playlist?,
                 lyricMatch: Bool = false,
                 height: CGFloat = 56,
                 count: Int,
                 play: @escaping () -> Void) {
        self.track = track
        self.position = position
        self.width = width
        self.page = page
        self.playlist = playlist
        self.count = count
        self.lyricMatch = lyricMatch
        self.height = height
        self.play = play
    }

    @Environment(Store.self) var store
    let track: Track
    let position: Int
    let width: CGFloat
    let page: Page
    let playlist: Playlist?
    let count: Int
    let lyricMatch: Bool
    let height: CGFloat
    let play: () -> Void
    @State private var hovered = false
    package var body: some View {
        let current = store.currentID == track.id
        let offline = store.offline(track)
        let running = current && store.isPlaying
        HStack(spacing: 0) {
            Button { current ? store.player.toggle() : play() } label: {
                Group {
                    if hovered { Image(systemName: running ? "pause.fill" : "play.fill") }
                    else if offline { Image(systemName: "externaldrive.badge.exclamationmark").font(.riffBody) }
                    else if running { Image(systemName: "waveform") }
                    else { Text(String(position+1)).monospacedDigit() }
                }.font(.riffLead).frame(width: 48, height: height).contentShape(Rectangle())
                    .foregroundStyle(current ? Color.riffAccent : hovered ? .riffText : .muted)
            }.help(offline ? L("waiting.for.drive.connection") : running ? L("pause") : L("play"))
            HStack(spacing: 12) {
                if !page.isAlbum {
                    Art(key: track.artwork, size: 40)
                        .overlay(RoundedRectangle(cornerRadius: RiffLayout.artworkRadius).fill(.black.opacity(hovered ? 0.24 : 0)))
                        .handCursor().onTapGesture { play() }
                }
                TrackLabel(spacing: 2) {
                    if lyricMatch { Text(L("lyrics.search.match")).font(.caption).foregroundStyle(Color.muted) }
                    Button(action: play) {
                        Text(track.title).font(.riffLead).lineLimit(1)
                            .foregroundStyle(current ? Color.riffAccent : .riffText)
                    }.help(track.title)
                    ArtistLine(track: track, color: hovered ? .riffText : .muted).font(.riffBody)
                }
            }.padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .leading)
            if !page.isAlbum && width > 510 {
                Group {
                    if page.isArtist || page == .replays { Text(count.formatted()).monospacedDigit().help(L("plays.on.this.mac")) }
                    else {
                        Button { store.go(.album(track.albumKey)) } label: { Text(MetadataPlaceholder.display(track.album)).lineLimit(1) }.help(track.album)
                    }
                }.foregroundStyle(hovered ? .riffText : Color.muted).padding(.trailing, 6)
                    .frame(width: width*0.25, alignment: .leading)
            }
            FavoriteButton(track: track).opacity(hovered || store.liked(track) ? 1 : 0).frame(width: 30)
            Text(clockText(track.duration)).monospacedDigit().foregroundStyle(Color.muted).lineLimit(1)
                .minimumScaleFactor(0.7).frame(width: 54, alignment: .trailing)
            Menu { TrackActions(track: track, playlist: playlist) } label: {
                Image(systemName: "ellipsis").icon(15, weight: .bold)
                    .frame(width: 39, height: 40).contentShape(Rectangle())
            }.riffMenu(width: 39, height: 40)
                .opacity(hovered ? 1 : 0).help(L("track.menu"))
        }
        .frame(height: height).contentShape(Rectangle())
        .background(hovered ? Color.riffOverlay.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .opacity(offline ? 0.53 : 1)
        .riffHover { hovered = $0 }
        .handCursor().onTapGesture(count: 2) { play() }
        .contextMenu { TrackActions(track: track, playlist: playlist) }
        .trackSwipeActions(track)
    }
}
