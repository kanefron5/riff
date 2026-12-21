import HistoryFeature
import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

package struct MusicProfileView: View {
    package init() {}
    @Environment(Store.self) private var store
    @State private var days = 0
    private let lilac = Color(hex: 0xc3a6ff)
    private let lime = Color(hex: 0xd4ff66)
    private let panel = RoundedRectangle(cornerRadius: RiffLayout.panelRadius)

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(Page.profile.name).font(.system(size: 30, weight: .heavy))
                    Spacer()
                    Picker("Период", selection: $days) {
                        Text("За всё время").tag(0)
                        Text("7 дней").tag(7)
                        Text("30 дней").tag(30)
                        Text("365 дней").tag(365)
                    }.labelsHidden().fixedSize()
                }
                HStack {
                    Chip(title: "Обзор", active: store.page == .profile) { store.go(.profile) }
                    Chip(title: "История", active: store.page == .history) { store.go(.history) }
                }
                if store.page == .history {
                    HistoryView(days: days)
                } else {
                    let data = MusicProfile(history: store.listens, catalog: store.catalog, days: days)
                    if data.total > 0 {
                        hero(data)
                        SoundProfileView(data: data)
                        rhythm(data)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                            ranking("Исполнители", data.artists, lime, data.total)
                            ranking("Жанры", data.genres, lilac, data.total)
                        }
                        if data.tagged < data.total {
                            Text("Без жанровых тегов или вне медиатеки · " + durationText(data.total - data.tagged))
                                .foregroundStyle(Color.muted)
                        }
                        if !data.tracks.isEmpty {
                            Text("Топ треков по времени").font(.title2.bold())
                            ForEach(Array(data.tracks.enumerated()), id: \.element.id) { index, track in
                                Button { store.player.play(data.tracks, at: index) } label: {
                                    HStack(spacing: 14) {
                                        Text("0\(index + 1)").font(.title2.bold()).foregroundStyle(lilac)
                                        Art(key: track.artwork, size: 46)
                                        VStack(alignment: .leading) {
                                            Text(track.title).bold()
                                            Text(track.artist).foregroundStyle(Color.muted)
                                        }.lineLimit(1)
                                        Spacer()
                                        Image(systemName: "play.fill")
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain).handCursor()
                            }
                        }
                    } else {
                        ContentUnavailableView("Нет прослушиваний", systemImage: "waveform",
                            description: Text("Включи музыку или выбери другой период."))
                    }
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hero(_ data: MusicProfile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("ВРЕМЯ С МУЗЫКОЙ").tracking(2).bold()
                Text(durationText(data.total)).font(.system(size: 54, weight: .black))
                    .lineLimit(1).minimumScaleFactor(0.45)
                if let first = data.artists.first {
                    Text("Исполнитель № 1  /  " + first.id).font(.title2.bold()).lineLimit(2)
                }
            }.foregroundStyle(.black)
            Spacer()
            ZStack {
                ForEach(0..<9) { i in
                    let diameter = CGFloat(148 + 22 * i)
                    Circle().stroke(.black, lineWidth: 7).frame(width: diameter, height: diameter)
                }
                Art(key: data.tracks.first?.artwork, size: 130)
                    .rotationEffect(.degrees(10)).shadow(radius: 9)
            }.frame(width: 160, height: 150).padding(.trailing, 32)
                .allowsHitTesting(false)
        }.padding(24).background(lilac).clipShape(panel)
    }

    private func rhythm(_ data: MusicProfile) -> some View {
        let peak = data.peak ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            Text("Пик прослушиваний · \(peak):00 - \(peak + 1):00").font(.title2.bold())
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<24, id: \.self) { hour in
                    Capsule().fill(hour == peak ? lime : .white.opacity(0.55))
                        .frame(height: max(3, 84 * data.hours[hour] / data.hours[peak]))
                        .help("\(hour):00 · " + durationText(data.hours[hour]))
                }
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(["00 · Ночь", "06 · Утро", "12 · День", "18 · Вечер"][i]).bold()
                        Text(data.periods[i].prefix(2).map(\.id).joined(separator: ", "))
                            .foregroundStyle(Color.muted).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(20).background(Color.raised, in: panel)
            .help("Время прослушивания по часу запуска и ведущие исполнители каждой части дня")
    }

    private func ranking(_ title: String, _ rows: [MusicProfile.Entry], _ color: Color, _ total: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            if rows.isEmpty { Text("Нет данных").foregroundStyle(Color.muted) }
            ForEach(rows) { row in
                HStack {
                    Text(row.id).lineLimit(1)
                    Spacer()
                    Text(row.seconds / total, format: .percent.precision(.fractionLength(1))).bold()
                }.padding(10).background {
                    GeometryReader { geo in
                        Rectangle().fill(color.opacity(0.24)).frame(width: geo.size.width * row.seconds / total)
                    }
                }.background(.white.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 7))
                    .help(row.id + " · " + durationText(row.seconds))
            }
            Spacer(minLength: 0)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color.raised, in: panel)
    }
}
