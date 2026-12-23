import RiffLocalization
import AppState
import RiffDomain
import RiffUI
import SettingsUI
import SwiftUI

package struct RecommendationSettings: View {
    package init() {}

    @Environment(Store.self) private var store

    private var explanation: String {
        let intro = L("for.my.wave.and.radio")
        let count = store.catalog.tracks.count
        guard !store.recommendations else { return intro }
        let time = count > 0 ? L("your.library.has.full.analysis", [String(describing: trackCount(count)), String(describing: AudioProgress.estimate(tracks: count))]) : ""
        return intro + L("the.first.analysis.may.take") + time + L("you.can.listen.to.music")
    }

    package var body: some View {
        @Bindable var settings = store
        SettingRow(title: L("local.recommendations"), detail: explanation) {
            Toggle(L("local.recommendations"), isOn: $settings.recommendations).handCursor()
        }
        SettingRow(title: L("new.release.search.depth"),
                   detail: L("how.far.back.to.search")) {
            FilterMenu(ReleaseSearchDepth.choices.map { ($0, ReleaseSearchDepth.title($0)) },
                       selection: $settings.releaseSearchYears, symbol: "calendar")
        }
        if store.recommendations { IndexSettings() }
        SettingRow(title: L("continuous.music"),
                   detail: store.recommendations ? L("find.similar.tracks.when.the") : L("enable.local.recommendations.first"),
                   help: L("when.an.album.playlist.or")) {
            Toggle(L("continuous.music"), isOn: $settings.continuation).handCursor().disabled(!store.recommendations)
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
            SettingRow(title: L("track.analysis.for.recommendations"), detail: L("tracks.processed.of", [String(describing: state.indexed), String(describing: state.total)])) {
                if store.paused || state.running {
                    Button(store.paused ? L("resume") : L("pause")) { store.paused.toggle() }.buttonStyle(SettingsButton())
                }
            }
            if store.paused {
                Text(L("analysis.paused")).foregroundStyle(Color.muted)
            } else if state.running && state.remaining > 0 {
                let time = AudioProgress.estimate(tracks: state.remaining, secondsPerTrack: state.secondsPerTrack)
                Text(L("remaining.you.can.keep.listening", [String(describing: time)]))
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            ProgressView(value: Double(state.indexed), total: Double(max(1,state.total)))
            if state.offline > 0 { Text(L("tracks.unavailable", [String(describing: state.offline)])) }
            if let error = state.error {
                Text(L("analysis.errors.detail", [String(describing: state.failed), String(describing: error)])).foregroundStyle(.orange).lineLimit(3)
            }
            HStack {
                Button(L("rebuild")) { rebuild = true; confirming = true }
                Button(L("reset")) { rebuild = false; confirming = true }
            }.buttonStyle(SettingsButton())
            Text("Discogs-EffNet · Pablo Alonso, MTG-UPF · CC BY-NC-SA 4.0")
                .font(.caption).foregroundStyle(Color.muted)
        }.disabled(store.resetting)
        .alert(L("delete.recommendation.index"), isPresented: $confirming) {
            Button(L("cancel"), role: .cancel) {}.handCursor()
            Button(rebuild ? L("rebuild") : L("reset"), role: .destructive) {
                store.resetAudio(rebuild: rebuild)
            }
        } message: {
            Text(rebuild ? L("analysis.will.restart.history.will") : L("analysis.will.pause.history.will"))
        }
    }
}
