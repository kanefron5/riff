import AppState
import RiffDomain
import RiffUI
import SettingsUI
import SwiftUI

package struct StorageSettings: View {
    package init() {}

    @Environment(Store.self) private var store

    private var directory: URL { store.directory }
    @State private var model = StorageViewModel()

    package var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Занято на диске")
                Text(model.usage.map { StorageUsage.formatted($0.total) } ??
                     (model.loading ? "Подсчёт…" : "Размер недоступен")).foregroundStyle(Color.muted)
                Spacer()
                Glyph("arrow.clockwise", "Обновить размер") { model.refresh() }.disabled(model.loading)
            }
            if let usage = model.usage {
                SettingRow(title: "База медиатеки", detail: "Треки, плейлисты, история и индекс рекомендаций.") {
                    Text(StorageUsage.formatted(usage.database)).monospacedDigit()
                }
                HStack {
                    Text("Кеш обложек")
                    Spacer()
                    Text(StorageUsage.formatted(usage.artwork)).monospacedDigit()
                }
            }
            SettingRow(title: "Кеш текстов песен", detail: "Удалить тексты из LRCLIB и историю неудачных поисков.") {
                Button(model.clearing ? "Очистка…" : "Очистить") { model.clearLyrics(in: store) }.buttonStyle(SettingsButton()).disabled(model.clearing)
            }
            SettingRow(title: "Папка хранилища", detail: directory.path) {
                Button("Открыть в Finder") { NSWorkspace.shared.open(directory) }.buttonStyle(SettingsButton())
            }
        }
        .font(.riffBody)
        .task(id: model.revision, priority: .utility) {
            await model.load(from: store)
        }
    }
}
