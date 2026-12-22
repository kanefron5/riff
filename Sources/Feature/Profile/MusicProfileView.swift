import HistoryFeature
import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

package struct MusicProfileView: View {
    package init() {}
    @Environment(Store.self) private var store
    private var days: Int { store.navigation.profileDays }
    @State private var model = ReportModel<MusicProfile>()
    @State private var day = Date()
    package var body: some View {
        NavigationScrollView(saved: { [entry = store.navigation] in entry.scroll.offset }, save: { [entry = store.navigation] in entry.scroll.offset = $0 }) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(store.profileDestination.name).font(.system(size: 30, weight: .heavy))
                    Spacer()
                    Picker("Период", selection: Bindable(store.navigation).profileDays) {
                        Text("За всё время").tag(0)
                        Text("7 дней").tag(7)
                        Text("30 дней").tag(30)
                        Text("365 дней").tag(365)
                    }.labelsHidden().fixedSize()
                }
                if store.recommendations {
                    HStack {
                        Chip(title: "Обзор", active: store.page == .profile) { store.go(.profile) }
                        Chip(title: "История", active: store.page == .history) { store.go(.history) }
                    }
                }
                if !store.recommendations || store.page == .history {
                    HistoryView(days: days)
                } else {
                    let key = ReportKey(store: store, days: days, now: day)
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
                ranking("Исполнители", data.artists, .profileLime, data.total)
                ranking("Жанры", data.genres, .profileLilac, data.total)
            }
            if data.tagged < data.total {
                Text("Без жанра · " + durationText(data.total - data.tagged))
                    .foregroundStyle(Color.muted)
            }
            if !data.tracks.isEmpty {
                Text("Топ треков по времени").font(.title2.bold())
                ForEach(Array(data.tracks.enumerated()), id: \.element.id) { index, track in
                    RankedTrackRow(track: track, rank: index + 1) {
                        store.player.play(data.tracks, at: index)
                    }
                }
            }
        } else {
            ContentUnavailableView("Нет прослушиваний", systemImage: "waveform",
                description: Text("Включи музыку или выбери другой период."))
        }
    }

    private func rhythm(_ data: MusicProfile) -> some View {
        let peak = data.peak ?? 0
        return ListeningChart("Пик прослушиваний · \(peak):00 - \(peak + 1):00", values: data.hours, label: { hour in
            "\(hour):00 · " + durationText(data.hours[hour])
        }) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(["00 · Ночь", "06 · Утро", "12 · День", "18 · Вечер"][i]).bold()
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
