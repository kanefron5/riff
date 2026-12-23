import RiffLocalization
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
        SettingRow(title: L("developer.demo"), detail: L("developer.demo.detail")) {
            Toggle(L("developer.demo"), isOn: Binding(get: { store.isDemo }, set: { store.requestDemoMode?($0) })).handCursor()
        }
        SettingRow(title: L("lyrics.online.search"), detail: L("lyrics.online.search.detail")) {
            Toggle(L("lyrics.online.search"), isOn: $settings.onlineLyricSearch).handCursor()
        }
        SettingRow(title: L("streaming.gain"),
                   detail: L("experimental.core.audio.engine.applied")) {
            Toggle(L("streaming.gain"), isOn: $settings.streamingGain).handCursor()
        }
        SettingRow(title: L("volume.leveling.indicator"),
                   detail: L("show.the.current.track.s")) {
            Toggle(L("volume.leveling.indicator"), isOn: $settings.showGainIndicator).handCursor()
        }
        SettingRow(title: L("recommendation.weight.history"),
                   detail: L("keep.the.last.1.000")) {
            HStack {
                Button(L("open.log")) { showing = true }
                    .buttonStyle(SettingsButton()).disabled(!log.enabled)
                Toggle(L("recording"), isOn: $log.enabled).labelsHidden()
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
                Text(L("weight.history")).font(.title.bold())
                Spacer()
                Glyph("xmark", L("close")) { dismiss() }
            }
            Picker(L("mode"), selection: $current) {
                Text(L("session.changes")).tag(false)
                Text(L("current.weights")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            Text(current
                 ? L("contribution.of.each.event.to")
                 : L("track.weight.change.and.resulting"))
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            SearchField(L("track.artist.or.reason"), text: $query)
            HStack {
                Text(L("time")).frame(width: 76, alignment: .leading)
                Text(L("track.and.reason"))
                Spacer()
                Text(current ? L("contribution") : L("change")).frame(width: 90, alignment: .trailing)
                Text(L("weight")).frame(width: 80, alignment: .trailing)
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
                    Text(query.isEmpty ? L("no.changes.yet.play.a") : L("nothing.found"))
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .padding(24).frame(width: 720, height: 520).background(Color.paneRI)
        .onExitCommand { dismiss() }
    }
}
