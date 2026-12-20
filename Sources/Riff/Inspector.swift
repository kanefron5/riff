import RiffUI
import SwiftUI

struct Inspector: View {
    @Environment(Store.self) var store
    let panel: Panel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel == .queue ? "Очередь" : "Сейчас играет").bold().font(.riffLead)
                Spacer()
                Glyph("xmark", "Закрыть", size: 14) { store.show(panel) }
            }.padding(14)
            InspectorContent(player: store.player, panel: panel)
        }
    }
}

private struct InspectorContent: View {
    @ObservedObject var player: Player
    let panel: Panel
    var body: some View {
        GeometryReader { geo in
            if panel == .queue && player.current != nil {
                PlaybackQueue(player: player)
            } else {
                ScrollView {
                    if let t = player.current {
                        NowPlaying(track: t, width: geo.size.width, waiting: player.waiting)
                    } else {
                        Text(panel == .queue ? "Очередь пуста" : "Выберите трек").foregroundStyle(Color.muted).padding(.top, 44)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}

private struct NowPlaying: View {
    @Environment(Store.self) private var store
    let track: Track
    let width: CGFloat
    let waiting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Art(key: track.artwork, size: max(80, width - 32), radius: 8)
            HStack {
                Text(track.title).font(.system(size: 23, weight: .bold)).lineLimit(3)
                Spacer()
                FavoriteButton(track: track, size: 21)
            }
            ArtistLine(track: track).font(.riffLead)
            Divider()
            Button { store.go(.album(track.albumKey)) } label: {
                Text(track.album).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.leading)
            }
            Text([track.genre, track.year > 0 ? String(track.year) : "", (track.path as NSString).pathExtension.uppercased()]
                .filter { !$0.isEmpty }.joined(separator: " • ")).foregroundStyle(Color.muted)
            if waiting { Text("Подключите диск, чтобы продолжить.").foregroundStyle(.orange) }
            if let source = store.sources.first(where: { $0.id == track.sourceID }) {
                Button { store.go(.settings) } label: {
                    Label(source.name, systemImage: "externaldrive").foregroundStyle(Color.muted).lineLimit(2)
                }
            }
            TrackListeningSummary(id: track.id)
        }.padding(.horizontal, 16).padding(.bottom, 24)
            .contextMenu { TrackActions(track: track) }
    }
}

private struct TrackListeningSummary: View {
    @Environment(Store.self) var store
    let id: String
    var body: some View {
        let count = HistoryStats.count(for: id, in: store.listens)
        if count.times > 0 {
            Divider()
            Text("Прослушано").bold()
            Text("\(durationText(count.seconds)) • запусков \(count.times)").foregroundStyle(Color.muted)
        }
    }
}
