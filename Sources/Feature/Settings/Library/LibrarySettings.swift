import RiffvelioLocalization
import AppState
import RiffvelioUI
import SettingsUI
import SwiftUI

package struct LibrarySettings: View {
    package init() {}

    @Environment(Store.self) private var store
    package var body: some View {
        @Bindable var settings = store
        SettingRow(title: L("album.artists.only"),
                   detail: L("show.names.from.the.album")) {
            Toggle(L("album.artists.only"), isOn: $settings.albumArtistsOnly).handCursor()
        }
        SettingRow(title: L("music.folders"), detail: L("riffvelio.also.searches.subfolders.for")) {
            Button(L("library.addFolder.action")) { store.pickFolder() }.buttonStyle(SettingsButton())
        }
        if !store.sources.isEmpty {
            SettingRow(title: L("library.update"), detail: L("with.auto.update.enabled.riffvelio")) {
                Button(L("update.all")) { store.scanAll() }.buttonStyle(SettingsButton())
                    .disabled(!store.canScanSources)
            }
            ForEach(store.sources) { source in FolderRow(source: source) }
            if !store.catalog.tracks.isEmpty {
                Button { store.go(.tracks) } label: {
                    HStack { Text(L("all.tracks")).bold(); Image(systemName: "chevron.right") }
                }
            }
        }
    }
}
