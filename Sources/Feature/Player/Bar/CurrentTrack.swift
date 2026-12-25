import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioPlayback
import RiffvelioUI
import SwiftUI

struct CurrentTrack: View {
    @Environment(Store.self) private var store
    @ObservedObject var player: Player

    var body: some View {
        if let track = player.current {
            HStack(spacing: 12) {
                Button { store.show(.nowPlaying) } label: { Art(key: track.artwork, size: 56) }
                TrackLabel {
                    Button { store.go(.album(track.albumKey)) } label: {
                        PlaybackTitle(title: track.title).id(track.id)
                    }.help(track.title)
                    if player.waiting {
                        Button { store.go(.settings) } label: {
                            Text(player.willResume ? L("waiting.for.drive") : L("drive.unavailable"))
                                .font(.riffvelioCaption).foregroundStyle(.orange).lineLimit(1)
                        }
                    } else if player.loading {
                        Text(L("loading")).font(.riffvelioCaption).foregroundStyle(Color.muted)
                    } else {
                        ArtistLine(track: track).font(.riffvelioCaption)
                    }
                }
                FavoriteButton(track: track, size: 16)
            }.padding(.leading, 16).padding(.trailing, 6)
                .contextMenu { TrackActions(track: track) }
        } else {
            Button { store.go(.tracks) } label: {
                HStack(spacing: 12) {
                    Art(key: nil, size: 56)
                    Text(L("select.a.track")).foregroundStyle(Color.muted)
                }.padding(.leading, 16)
            }
        }
    }
}

private struct PlaybackTitle: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0

    var body: some View {
        let label = Text(verbatim: title).font(.riffvelioMedium).lineLimit(1)
        ViewThatFits(in: .horizontal) {
            label.fixedSize()
            if !reduceMotion {
                label.hidden().overlay {
                    GeometryReader { bounds in
                        let distance = max(0, textWidth - bounds.size.width)
                        label.fixedSize()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                            .keyframeAnimator(initialValue: CGFloat.zero, repeating: distance > 0) { content, offset in
                                content.offset(x: offset)
                            } keyframes: { _ in
                                LinearKeyframe(0, duration: 1.5)
                                LinearKeyframe(-distance, duration: distance / 30)
                                LinearKeyframe(-distance, duration: 1.5)
                                MoveKeyframe(0)
                            }
                            .id(distance)
                    }
                    .clipped()
                }
            } else {
                label
            }
        }
        .accessibilityLabel(Text(verbatim: title))
    }
}
