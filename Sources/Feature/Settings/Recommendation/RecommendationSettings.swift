import AppState
import RiffDomain
import RiffUI
import SettingsUI
import SwiftUI

package struct RecommendationSettings: View {
    package init() {}

    @Environment(Store.self) private var store

    private var explanation: String {
        let intro = "Для «Моей волны» и радио Riff сравнивает звучание треков по нескольким фрагментам каждой записи. Всё происходит на этом Mac."
        let count = store.catalog.tracks.count
        guard !store.recommendations else { return intro }
        let time = count > 0 ? " В вашей медиатеке \(trackCount(count)). На полный анализ потребуется \(AudioProgress.estimate(tracks: count))." : ""
        return intro + "\n\nПервый анализ может занять много времени." + time + " Музыку можно слушать сразу. После перезапуска анализ продолжится."
    }

    package var body: some View {
        @Bindable var settings = store
        SettingRow(title: "Локальные рекомендации", detail: explanation) {
            Toggle("Локальные рекомендации", isOn: $settings.recommendations).handCursor()
        }
        SettingRow(title: "Глубина поиска новых релизов",
                   detail: "За какой период искать альбомы и синглы исполнителей. Проверка выполняется раз в сутки.") {
            FilterMenu(ReleaseSearchDepth.choices.map { ($0, ReleaseSearchDepth.title($0)) },
                       selection: $settings.releaseSearchYears, symbol: "calendar")
        }
        if store.recommendations { IndexSettings() }
        SettingRow(title: "Музыка без остановки",
                   detail: store.recommendations ? "Подбирать похожие треки, когда очередь закончится." : "Сначала включите локальные рекомендации.",
                   help: "Когда закончится альбом, плейлист или очередь, Riff продолжит играть музыку из вашей медиатеки. Он подберёт треки по тому, что вы только что слушали и что вам нравится. Если включён повтор, сначала выключите его. Настройка действует и после последнего трека радио. «Моя волна» работает независимо от неё.") {
            Toggle("Музыка без остановки", isOn: $settings.continuation).handCursor().disabled(!store.recommendations)
        }
    }
}

private struct IndexSettings: View {
    @Environment(Store.self) private var store
    @State private var rebuild = false
    @State private var confirming = false
    var body: some View {
        let state = store.progress
        VStack(alignment: .leading, spacing: 12) {
            SettingRow(title: "Анализ треков для рекомендаций", detail: "Обработано треков: \(state.indexed) из \(state.total)") {
                if store.paused || state.running {
                    Button(store.paused ? "Продолжить" : "Пауза") { store.paused.toggle() }.buttonStyle(SettingsButton())
                }
            }
            if store.paused {
                Text("Анализ приостановлен").foregroundStyle(Color.muted)
            } else if state.running && state.remaining > 0 {
                let time = AudioProgress.estimate(tracks: state.remaining, secondsPerTrack: state.secondsPerTrack)
                Text("До завершения \(time). Можно продолжать слушать музыку.")
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            ProgressView(value: Double(state.indexed), total: Double(max(1,state.total)))
            if state.offline > 0 { Text("Нет доступа к трекам: \(state.offline)") }
            if let error = state.error {
                Text("Ошибок: \(state.failed) · \(error)").foregroundStyle(.orange).lineLimit(3)
            }
            HStack {
                Button("Перестроить") { rebuild = true; confirming = true }
                Button("Сбросить") { rebuild = false; confirming = true }
            }.buttonStyle(SettingsButton())
            Text("Discogs-EffNet · Pablo Alonso, MTG-UPF · CC BY-NC-SA 4.0")
                .font(.caption).foregroundStyle(Color.muted)
        }.disabled(store.resetting)
        .alert("Удалить индекс рекомендаций?", isPresented: $confirming) {
            Button("Отмена", role: .cancel) {}.handCursor()
            Button(rebuild ? "Перестроить" : "Сбросить", role: .destructive) {
                store.resetAudio(rebuild: rebuild)
            }
        } message: {
            Text(rebuild ? "Анализ начнётся заново. История сохранится." : "Анализ встанет на паузу. История сохранится.")
        }
    }
}
