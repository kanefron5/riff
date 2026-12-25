import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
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
                Text(L("disk.usage"))
                Text(model.usage.map { StorageUsage.formatted($0.total) } ??
                     (model.loading ? L("calculating") : L("size.unavailable"))).foregroundStyle(Color.muted)
                Spacer()
                Glyph("arrow.clockwise", L("refresh.size")) { model.refresh() }.disabled(model.loading)
            }
            if let usage = model.usage {
                SettingRow(title: L("library.database"), detail: L("tracks.playlists.history.and.recommendation")) {
                    Text(StorageUsage.formatted(usage.database)).monospacedDigit()
                }
                HStack {
                    Text(L("artwork.cache"))
                    Spacer()
                    Text(StorageUsage.formatted(usage.artwork)).monospacedDigit()
                }
            }
            SettingRow(title: L("release.artwork.cache"), detail: model.usage.map { StorageUsage.formatted($0.releaseArtwork) } ?? L("size.unavailable")) {
                Button(L("clear")) { model.clearReleaseArtwork(in: directory) }
                    .buttonStyle(SettingsButton())
                    .disabled(model.clearing || model.usage?.releaseArtwork == 0)
            }
            SettingRow(title: L("lyrics.cache"), detail: L("delete.lrclib.lyrics.and.failed")) {
                Button(model.clearing ? L("clearing") : L("clear")) { model.clearLyrics(in: store) }.buttonStyle(SettingsButton()).disabled(model.clearing)
            }
            SettingRow(title: L("storage.folder"), detail: directory.path) {
                Button(L("open.in.finder")) { NSWorkspace.shared.open(directory) }.buttonStyle(SettingsButton())
            }
        }
        .alert(L("release.artwork.clear.failed"), isPresented: $model.artworkClearFailed) {
            Button(L("close"), role: .cancel) {}
        }
        .font(.riffvelioBody)
        .task(id: model.revision, priority: .utility) {
            await model.load(from: store)
        }
    }
}
