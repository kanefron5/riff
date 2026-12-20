import AppState
import RiffUI
import SettingsUI
import SwiftUI

package struct LibrarySettings: View {
    package init() {}

    @Environment(Store.self) private var store
    package var body: some View {
        @Bindable var settings = store
        SettingRow(title: "Только исполнители альбомов",
                   detail: "В разделе «Исполнители» показывать имена из тега Album Artist. Если тег пуст, использовать первого исполнителя трека. Приглашённых артистов по-прежнему можно найти по трекам.") {
            Toggle("Только исполнители альбомов", isOn: $settings.albumArtistsOnly).handCursor()
        }
        SettingRow(title: "Папки с музыкой", detail: "Riff ищет треки и во вложенных папках. При отключении диска список треков сохранится.") {
            Button("Добавить папку") { store.pickFolder() }.buttonStyle(SettingsButton())
        }
        if !store.sources.isEmpty {
            SettingRow(title: "Обновление медиатеки", detail: "При автообновлении Riff проверяет папки при запуске и каждые 10 минут.") {
                Button("Обновить все") { store.scanAll() }.buttonStyle(SettingsButton())
                    .disabled(!store.canScanSources)
            }
            ForEach(store.sources) { source in FolderRow(source: source) }
            if !store.catalog.tracks.isEmpty {
                Button { store.go(.tracks) } label: {
                    HStack { Text("Все треки").bold(); Image(systemName: "chevron.right") }
                }
            }
        }
    }
}
