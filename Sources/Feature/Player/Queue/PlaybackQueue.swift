import RiffLocalization
import MusicUI
import RiffDomain
import RiffPlayback
import RiffUI
import SwiftUI

package struct PlaybackQueue: View {
    package init(player: Player) {
        self.player = player
    }

    @ObservedObject var player: Player

    private struct Version: Equatable {
        let revision: UUID
        let current: Int
        let mix: Mix?
    }

    package var body: some View {
        let tracks = player.queue
        let version = Version(revision: player.queueRevision, current: player.index, mix: player.mix)
        let offset = version.mix == nil ? 0 : 1
        ReusableTable(version: version, count: tracks.count + offset, height: 55,
                      initialRow: version.current + offset,
                      reorder: TableReorder(revision: version.revision, firstRow: offset, trailingInset: 40,
                                            click: { player.play(at: $0 - offset) }) { from, to in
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
                    }.foregroundStyle(Color.greenRI).padding(8)
                } else {
                    let i = row - offset
                    let t = tracks[i]
                    HStack(spacing: 8) {
                        Button { player.play(at: i) } label: {
                            HStack(spacing: 8) {
                                Art(key: t.artwork, size: 39)
                                TrackSummary(t.title, detail: MetadataPlaceholder.display(t.artist), style: .queue, current: i == version.current)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        Glyph("xmark", L("remove.from.queue"), size: 12, side: 22) { player.remove(at: i) }
                    }.padding(RiffLayout.trackInset).background(i == version.current ? .white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: RiffLayout.rowRadius))
                        .id(t.id).contextMenu { TrackActions(track: t) }
                }
            }.padding(.horizontal, 7)
        }
    }
}
