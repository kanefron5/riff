import RiffvelioLocalization
import AppState
import SettingsUI
import RiffvelioPlayback
import RiffvelioUI
import SwiftUI

package struct CrossfadeSettings: View {
    package init(player: Player) {
        self.player = player
    }

    @ObservedObject var player: Player

    @Environment(Store.self) private var store

    package var body: some View {
        @Bindable var settings = store
        SettingRow(title: L("volume.leveling"),
                   detail: L("riffvelio.analyzes.tracks.in.the")) {
            Toggle(L("volume.leveling"), isOn: $settings.normalization).handCursor()
        }
        if store.normalization && !store.loudnessStatus.isEmpty {
            Text(store.loudnessStatus).font(.riffvelioBody).foregroundStyle(Color.muted).monospacedDigit()
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("crossfade.between.tracks"))
                Spacer()
                Text(L("sec", [String(describing: player.crossfade)])).monospacedDigit().foregroundStyle(Color.riffvelioAccent)
            }
            Text(L("adjust.fade.and.overlap.duration")).foregroundStyle(Color.muted)
            HStack(spacing: 12) {
                Text(L("0.sec"))
                Slider(value: Binding(get: { Double(player.crossfade) },
                                      set: { player.crossfade = Int($0.rounded()) }), in: 0...12).handCursor()
                    .accessibilityLabel(L("crossfade.between.tracks"))
                    .accessibilityValue(L("sec", [String(describing: player.crossfade)]))
                Text(L("12.sec"))
            }.foregroundStyle(Color.muted).padding(.top, 6)
        }.font(.riffvelioBody)
    }
}
