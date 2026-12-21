import AppState
import RiffDomain
import RiffPlayback
import RiffUI
import SwiftUI

package struct PlaybackBar: View {
    package init(player: Player) {
        self.player = player
    }

    @Environment(Store.self) var store
    @ObservedObject var player: Player
    package var body: some View {
        GeometryReader { geo in
            let side = min(370, geo.size.width * 0.30)
            HStack(spacing: 0) {
                CurrentTrack(player: player).frame(width: side, alignment: .leading)
                TransportControls(player: player).frame(maxWidth: .infinity)
                options.frame(width: side, alignment: .trailing)
            }.frame(height: 88)
        }
        .task(id: player.current?.id) {
            await store.loadLyrics()
        }
        .onChange(of: player.current?.id, initial: true) { _, value in store.currentID = value }
        .onChange(of: player.willResume, initial: true) { _, value in store.isPlaying = value }
    }

    private var gainIndicator: some View {
        switch player.normalizationState {
        case .disabled:
            return GainIndicator(symbol: "power", text: "Выкл.", detail: "Выравнивание громкости выключено")
        case .idle:
            return GainIndicator(symbol: "waveform", text: "Нет трека", detail: "Нет загруженного трека")
        case .unmeasured:
            return GainIndicator(symbol: "clock", text: "Без анализа",
                                 detail: "При загрузке трека результат анализа ещё не был доступен")
        case .applied(let db):
            let value = abs(db) < 0.05 ? 0 : db
            let text = value == 0 ? "0 дБ" : String(format: "%+.1f дБ", locale: Locale(identifier: "ru_RU"), value)
            let symbol = value == 0 ? "equal" : (value > 0 ? "arrow.up" : "arrow.down")
            let action = value == 0 ? "Без изменения громкости" : (value > 0 ? "Усиление" : "Ослабление")
            return GainIndicator(symbol: symbol, text: text, detail: "\(action) · \(text)", active: value != 0)
        }
    }

    private var options: some View {
        HStack(spacing: 1) {
            Glyph("rectangle.stack", "Сейчас играет", side: 30, active: store.panel == .nowPlaying) { store.show(.nowPlaying) }
            LyricsButton(active: store.showingLyrics) {
                store.showingLyrics.toggle()
            }
            .disabled(store.lyrics == nil)
            .overlay(alignment: .bottom) {
                if store.showingLyrics { Circle().fill(Color.greenRI).frame(width: 4, height: 4) }
            }
            Glyph("list.bullet", "Очередь", side: 30, active: store.panel == .queue) { store.show(.queue) }
            Glyph(player.volume == 0 ? "speaker.slash" : player.volume < 0.4 ? "speaker.wave.1" : "speaker.wave.2",
                  "Выключить или включить звук", side: 28) { player.toggleMute() }
            Scrubber(value: player.volume, maximum: 1, label: "Громкость") { player.volume = $0 }
                .frame(width: 92)
                .overlay {
                    if store.showGainIndicator {
                        gainIndicator.offset(y: -23)
                    }
                }
                .padding(.trailing, 6)
            Glyph("arrow.up.left.and.arrow.down.right", "На весь экран", side: 30) { NSApp.keyWindow?.toggleFullScreen(nil) }
        }.padding(.trailing, 9)
    }
}

private struct TransportControls: View {
    @Environment(Store.self) private var store
    @ObservedObject var player: Player

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Glyph("shuffle", "Перемешать", active: player.shuffled) { player.toggleShuffle() }
                    .overlay(alignment: .bottom) { if player.shuffled { Circle().fill(Color.greenRI).frame(width: 4, height: 4) } }
                Glyph("backward.end.fill", "Предыдущий трек") { player.previous() }.disabled(player.current == nil)
                PlayButton(playing: player.willResume, side: 32, light: true) { store.togglePlayback() }
                    .padding(.horizontal, 4)
                Glyph("forward.end.fill", "Следующий трек") { player.next() }.disabled(player.current == nil)
                Glyph(player.repeatMode == .one ? "repeat.1" : "repeat",
                      player.repeatMode == .one ? "Повтор трека" : player.repeatMode == .all ? "Повтор очереди" : "Включить повтор",
                      active: player.repeatMode != .off) { player.cycleRepeat() }
                    .overlay(alignment: .bottom) {
                        if player.repeatMode != .off { Circle().fill(Color.greenRI).frame(width: 4, height: 4) }
                    }
            }
            HStack(spacing: 8) {
                Text(clockText(player.elapsed)).frame(minWidth: 34, alignment: .trailing)
                Scrubber(value: player.elapsed, maximum: player.duration, label: "Позиция") { player.seek($0) }
                Text(clockText(player.duration)).frame(minWidth: 34, alignment: .leading)
            }
            .font(.riffCaption).monospacedDigit().foregroundStyle(Color.muted).frame(maxWidth: 585)
        }
    }
}
