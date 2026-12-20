import RiffUI
import SwiftUI

struct StorageSettings: View {
    let directory: URL
    @State private var usage: StorageUsage?
    @State private var loading = true
    @State private var revision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Занято на диске")
                Text(usage.map { StorageUsage.formatted($0.total) } ??
                     (loading ? "Подсчёт…" : "Размер недоступен")).foregroundStyle(Color.muted)
                Spacer()
                Glyph("arrow.clockwise", "Обновить размер") { revision += 1 }.disabled(loading)
            }
            if let usage {
                SettingRow(title: "База медиатеки", detail: "Треки, плейлисты, история и индекс рекомендаций.") {
                    Text(StorageUsage.formatted(usage.database)).monospacedDigit()
                }
                HStack {
                    Text("Кеш обложек")
                    Spacer()
                    Text(StorageUsage.formatted(usage.artwork)).monospacedDigit()
                }
            }
            SettingRow(title: "Папка хранилища", detail: directory.path) {
                Button("Открыть в Finder") { NSWorkspace.shared.open(directory) }.buttonStyle(SettingsButton())
            }
        }
        .font(.riffBody)
        .task(id: revision, priority: .utility) {
            loading = true
            let result = await StorageUsage.load(in: directory)
            guard !Task.isCancelled else { return }
            usage = result
            loading = false
        }
    }
}
