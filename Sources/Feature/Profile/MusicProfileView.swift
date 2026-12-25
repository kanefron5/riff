import RiffvelioLocalization
import HistoryFeature
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct MusicProfileView: View {
    package init() {}
    @State private var day = Date()
    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview
    private var currentEntry: NavigationEntry { preview ?? store.navigation }
    private var days: Int { currentEntry.profileDays }
    @State private var model = ReportModel<MusicProfile>()
    package var body: some View {
        NavigationScrollView(saved: { [entry = currentEntry] in entry.scroll.offset }, save: { [entry = currentEntry] in entry.scroll.offset = $0 }) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(store.profileDestination.name).font(.system(size: 30, weight: .heavy))
                    Spacer()
                    Picker(L("period"), selection: Bindable(currentEntry).profileDays) {
                        Text(L("history.allTime")).tag(0)
                        Text(L("7.days")).tag(7)
                        Text(L("30.days")).tag(30)
                        Text(L("365.days")).tag(365)
                    }.labelsHidden().fixedSize()
                }
                if store.recommendations {
                    HStack {
                        Chip(title: L("overview"), active: currentEntry.page == .profile) { store.go(.profile) }
                        Chip(title: L("history"), active: currentEntry.page == .history) { store.go(.history) }
                    }
                }
                if !store.recommendations || currentEntry.page == .history {
                    HistoryView(days: days)
                } else {
                    let key = ReportKey(store: store, days: days, now: store.fixedDisplayDate ?? day)
                    VStack(alignment: .leading, spacing: 18) {
                        if let data = model.value {
                            overview(data)
                        } else {
                            ProgressView()
                        }
                    }
                    .task(id: key) { await model.update(key, store: store) }
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in day = Date() }
    }

    @ViewBuilder private func overview(_ data: MusicProfile) -> some View {
        if data.total > 0 {
            ListeningBanner(duration: durationText(data.total), artist: data.artists.first?.id,
                            artwork: data.tracks.first?.artwork)
            SoundProfileView(data: data).id(ObjectIdentifier(data))
            rhythm(data)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                ranking(L("artists"), data.artists, .profileHighlight, data.total)
                ranking(L("genres"), data.genres, .profileVioletInk, data.total)
            }
            if data.tagged < data.total {
                Text(L("catalog.noGenre.prefix") + durationText(data.total - data.tagged))
                    .foregroundStyle(Color.muted)
            }
            if !data.tracks.isEmpty {
                Text(L("top.tracks.by.listening.time")).font(.title2.bold())
                ForEach(Array(data.tracks.enumerated()), id: \.element.id) { index, track in
                    RankedTrackRow(track: track, rank: index + 1) {
                        store.player.play(data.tracks, at: index)
                    }
                }
            }
        } else {
            ContentUnavailableView(L("no.listens"), systemImage: "waveform",
                description: Text(L("play.music.or.choose.another")))
        }
    }

    private func rhythm(_ data: MusicProfile) -> some View {
        let peak = data.peak ?? 0
        return ListeningChart(L("listening.peak.00.00", [String(describing: peak), String(describing: peak + 1)]), values: data.hours, label: { hour in
            "\(hour):00 · " + durationText(data.hours[hour])
        }) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 5) {
                        Text([L("00.night"), L("06.morning"), L("12.day"), L("18.evening")][i]).bold()
                        Text(data.periods[i].prefix(2).map(\.id).joined(separator: ", "))
                            .foregroundStyle(Color.muted).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func ranking(_ title: String, _ rows: [MusicProfile.Entry], _ color: Color, _ total: Double) -> some View {
        RankingCard(title, rows: rows.map {
            .init($0.id, share: $0.seconds / total, detail: durationText($0.seconds))
        }, color: color)
    }
}
