import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

struct FeaturedAlbum: View {
    @Environment(Store.self) var store
    let track: Track
    var width: CGFloat
    var body: some View {
        let artist = store.albumArtistsOnly ? track.creditedArtist : (track.artists.first ?? track.artist)
        let album = store.catalog.items(.album(track.albumKey))
        let now = album.contains(where: { $0.id == store.currentID })
        VStack(alignment: .leading, spacing: 20) {
            Button { store.go(.artist(artist)) } label: {
                HStack(spacing: 12) {
                    Art(key: track.artwork, size: 48, artist: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Недавно добавлено").font(.riffCaption).foregroundStyle(Color.muted)
                        Text(artist).font(.riffHeading).lineLimit(1)
                    }
                }
            }
            HStack(spacing: 16) {
                Button { store.go(.album(track.albumKey)) } label: {
                    Art(key: track.artwork, size: max(115, min(220, width * 0.36))).shadow(color: .black.opacity(0.6), radius: 16)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text((album.count > 1 ? "Альбом" : "Сингл") + " • " + track.artist)
                        .foregroundStyle(Color.muted).lineLimit(1)
                    Button { store.go(.album(track.albumKey)) } label: {
                        Text(track.album).font(.riffHeading).lineLimit(2)
                    }
                    HStack(spacing: 18) {
                        PlayButton(playing: now && store.isPlaying, side: 32, light: true) {
                            if now { store.player.toggle() } else { store.player.play(album, at: 0) }
                        }
                        FavoriteButton(track: track, size: 21)
                    }.padding(.top, 8)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
