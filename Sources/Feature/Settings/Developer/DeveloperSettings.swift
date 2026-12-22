import AppState
import MusicUI
import RiffUI
import SettingsUI
import SwiftUI

package struct DeveloperSettings: View {
    package init() {}

    @Environment(Store.self) private var store
    @State private var showing = false

    package var body: some View {
        @Bindable var settings = store
        @Bindable var log = store.weightLog
        SettingRow(title: "Потоковое усиление",
                   detail: "Экспериментальный движок Core Audio. Применяется при загрузке следующего трека.") {
            Toggle("Потоковое усиление", isOn: $settings.streamingGain).handCursor()
        }
        SettingRow(title: "Индикатор выравнивания громкости",
                   detail: "Показывать над ползунком громкости поправку для текущего трека в дБ.") {
            Toggle("Индикатор выравнивания громкости", isOn: $settings.showGainIndicator).handCursor()
        }
        SettingRow(title: "История весов рекомендаций",
                   detail: "Хранить последние 1 000 изменений в памяти до выхода из Riff или отключения записи.") {
            HStack {
                Button("Открыть журнал") { showing = true }
                    .buttonStyle(SettingsButton()).disabled(!log.enabled)
                Toggle("Запись", isOn: $log.enabled).labelsHidden()
                    .onChange(of: log.enabled) {
                        store.refreshWeightLog()
                    }
            }
        }
        .sheet(isPresented: $showing) { WeightPanel() }
    }
}

private struct WeightPanel: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    @State private var current = false
    private struct Key: Equatable {
        let catalog: UUID
        let history: UUID
        let latestChange: UUID?
        let current: Bool
        let query: String
    }
    @State private var cache = ListCache<Key, [WeightLog.Entry]>()

    var body: some View {
        let key = Key(catalog: store.catalog.revision, history: store.historyRevision,
                      latestChange: store.weightLog.changes.first?.id, current: current, query: query)
        let rows = cache.value(for: key) { store.weightEntries(current: current, query: query) }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("История весов").font(.title.bold())
                Spacer()
                Glyph("xmark", "Закрыть") { dismiss() }
            }
            Picker("Режим", selection: $current) {
                Text("Изменения за сеанс").tag(false)
                Text("Текущие веса").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            Text(current
                 ? "Вклад каждого события в текущий вес трека. Учитываются избранное, плейлисты и последние 5 000 прослушиваний. Для плейлистов дата добавления неизвестна."
                 : "Изменение и вес трека после действия. Влияние прослушиваний со временем снижается. Это снижение отдельно не записывается.")
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            SearchField("Трек, исполнитель или причина", text: $query)
            HStack {
                Text("Время").frame(width: 76, alignment: .leading)
                Text("Трек и причина")
                Spacer()
                Text(current ? "Вклад" : "Изменение").frame(width: 90, alignment: .trailing)
                Text("Вес").frame(width: 80, alignment: .trailing)
            }.font(.caption).foregroundStyle(Color.muted)
            ReusableTable(version: key, count: rows.count, height: 60, automaticHeight: true) { index in
                let row = rows[index]
                VStack(spacing: 10) {
                    Divider()
                    HStack {
                        if let date = row.date {
                            Text(date.formatted(date: current ? .numeric : .omitted, time: current ? .omitted : .standard)).font(.caption).frame(width: 76, alignment: .leading)
                                .help(date.formatted(date: .numeric, time: .standard))
                        } else {
                            Text("-").frame(width: 76, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.title).lineLimit(1).help(row.title)
                            Text(row.reason).foregroundStyle(Color.muted).font(.callout)
                        }
                        Spacer()
                        Text(String(format: "%+.3f", row.delta))
                            .foregroundStyle(row.delta > 0 ? Color.greenRI : Color.orange)
                            .frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.3f", row.total)).frame(width: 80, alignment: .trailing)
                    }.monospacedDigit()
                }.padding(.bottom, 10).id(row.id)
            }.overlay {
                if rows.isEmpty {
                    Text(query.isEmpty ? "Пока нет изменений. Включите трек или добавьте его в избранное." : "Ничего не найдено")
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .padding(24).frame(width: 720, height: 520).background(Color.paneRI)
        .onExitCommand { dismiss() }
    }
}
