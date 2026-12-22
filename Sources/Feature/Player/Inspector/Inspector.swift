import AppState
import NowPlayingFeature
import QueueFeature
import RiffDomain
import RiffPlayback
import RiffUI
import SwiftUI

package struct Inspector: View {
    package init(panel: Panel) {
        self.panel = panel
    }

    @Environment(Store.self) var store
    let panel: Panel
    package var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel == .queue ? "Очередь" : "Сейчас играет").bold().font(.riffLead)
                Spacer()
                Glyph("xmark", "Закрыть", size: 14) { store.show(panel) }
            }.padding(14)
            if panel == .queue, store.analyzingRadioID != nil {
                RiffProgressLabel("Анализируем трек для радио…")
                    .padding(.horizontal, RiffLayout.panelInset).padding(.bottom, 10)
            }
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
