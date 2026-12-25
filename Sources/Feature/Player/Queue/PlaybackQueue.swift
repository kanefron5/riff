import RiffvelioLocalization
import MusicUI
import RiffvelioDomain
import RiffvelioPlayback
import RiffvelioUI
import SwiftUI

package struct PlaybackQueue: View {
    package init(player: Player) {
        self.player = player
    }

    @ObservedObject var player: Player

    private struct Version: Equatable {
        let revision: UUID
        let current: Int
        let playing: Bool
        let mix: Mix?
    }

    package var body: some View {
        let tracks = player.queue
        let version = Version(revision: player.queueRevision, current: player.index, playing: player.playing, mix: player.mix)
        let offset = version.mix == nil ? 0 : 1
        ReusableTable(version: version, count: tracks.count + offset, height: 55,
                      initialRow: version.current + offset,
                      reorder: TableReorder(revision: version.revision, firstRow: offset, trailingInset: 40,
                                            click: { row in
                          let index = row - offset
                          if index == player.index { player.toggle() }
                          else { player.play(at: index) }
                      }) { from, to in
                          guard player.queueRevision == version.revision else { return }
                          player.moveQueue(from: from - offset, to: to - offset)
                      }) { row in
            Group {
                if row == 0, let mode = version.mix {
                    HStack {
                        Image(systemName: "waveform")
                        Text(mode.title).bold()
                        Spacer()
                        Glyph("stop.circle", L("stop.selection"), size: 16) { player.stopForQueue() }
                    }.foregroundStyle(Color.riffvelioAccent).padding(8)
                } else {
                    let i = row - offset
                    let t = tracks[i]
                    QueueTrackRow(track: t, current: i == version.current,
                                  running: i == version.current && version.playing,
                                  play: {
                                      if i == player.index { player.toggle() }
                                      else { player.play(at: i) }
                                  }, remove: { player.remove(at: i) })
                        .id(t.id).contextMenu { TrackActions(track: t) }.trackSwipeActions(t)
                }
            }.padding(.horizontal, 7)
        }
    }
}

private struct QueueTrackRow: View {
    let track: Track
    let current: Bool
    let running: Bool
    let play: () -> Void
    let remove: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: play) {
                HStack(spacing: 8) {
                    TrackArtwork(key: track.artwork, size: 39, hovered: hovered, running: running)
                    TrackSummary(track.title, detail: MetadataPlaceholder.display(track.artist), style: .queue, current: current)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .help(running ? L("pause") : L("play"))
            Glyph("xmark", L("remove.from.queue"), size: 12, side: 22, action: remove)
        }
        .padding(RiffvelioLayout.trackInset)
        .contentShape(Rectangle())
        .background(hovered ? Color.riffvelioOverlay.opacity(0.09) : current ? Color.riffvelioOverlay.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: RiffvelioLayout.rowRadius))
        .riffvelioHover { hovered = $0 }
    }
}
