import RiffUI
import SwiftUI

struct PlaybackQueue: View {
    @ObservedObject var player: Player

    var body: some View {
        ScrollViewReader { reader in
            LazyVStack(spacing: 2) {
                if let mode = player.mix {
                    HStack {
                        Image(systemName: "waveform")
                        Text(mode.title).bold()
                        Spacer()
                        Glyph("stop.circle", "Остановить подбор", size: 16) { player.stopForQueue() }
                    }.foregroundStyle(Color.greenRI).padding(8)
                }
                ForEach(player.queue.indices, id: \.self) { i in
                    let t = player.queue[i]
                    HStack(spacing: 8) {
                        Button { player.play(at: i) } label: {
                            HStack(spacing: 8) {
                                Art(key: t.artwork, size: 39)
                                TrackSummary(t.title, detail: t.artist, style: .queue, current: i == player.index)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        Glyph("xmark", "Убрать из очереди", size: 12, side: 22) { player.remove(at: i) }
                    }.padding(RiffLayout.trackInset).background(i == player.index ? .white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: RiffLayout.rowRadius))
                        .id(i).contextMenu { TrackActions(track: t) }
                }
            }.padding(.horizontal, 7).onAppear { reader.scrollTo(player.index, anchor: .top) }
        }
    }
}
