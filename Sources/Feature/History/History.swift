import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

package struct HistoryView: View {
    let days: Int
    package init(days: Int) { self.days = days }

    @Environment(Store.self) var store
    @State private var model = HistoryViewModel()

    private struct Removal {
        let ids: Set<String>
        let label: String
    }
    @State private var removal: Removal?

    package var body: some View {
        let (key, snapshot) = model.content(history: store.listens, revision: store.historyRevision, catalog: store.catalog, selectedRange: days)
        let history = snapshot.history
        let stats = snapshot.stats
        VStack(alignment: .leading, spacing: 18) {
            if !history.isEmpty {
                HStack(spacing: 10) {
                    metric("Запуски", history.count.formatted())
                    metric("Повторы", stats.loops.formatted())
                    Button { store.go(.replays) } label: {
                        Label("На повторе", systemImage: "repeat")
                    }.handCursor()
                }
                week(stats)
                Text("Последние прослушивания").font(.system(size: 22, weight: .bold)).padding(.top, 5)
                ReusableTable(version: key, count: snapshot.rows.count, height: 57,
                              embedded: true, heights: snapshot.heights) { index in
                    switch snapshot.rows[index] {
                    case .session(let session):
                        HStack {
                            Text(session.label).font(.headline)
                            Spacer()
                            if session.events.count > 1 {
                                trash(session.events, label: session.label)
                            }
                        }.padding(.top, 12).foregroundStyle(Color.muted)
                    case .event(let event):
                        historyRow(event).id(event.id)
                    }
                }.frame(height: snapshot.height)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 46, weight: .light)).foregroundStyle(Color.muted)
                    Text("Пока нет прослушиваний").font(.system(size: 21, weight: .bold))
                    Text("Здесь появятся треки, время прослушивания и повторы.")
                        .foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    Chip(title: "Все треки", active: true) { store.go(.tracks) }.padding(.top, 8)
                }.padding(.top, 58).frame(maxWidth: .infinity)
            }
        }
        .alert(removal?.ids.count == 1 ? "Удалить прослушивание?" : "Удалить сессию?",
               isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
               presenting: removal) { selection in
            Button("Удалить", role: .destructive) { store.deleteListens(selection.ids) }
            Button("Отмена", role: .cancel) {}
        } message: { selection in
            Text("\(selection.label)\nИз истории и рекомендаций будут исключены выбранные записи (\(selection.ids.count)).")
        }
    }

    private func trash(_ events: [Listen], label: String) -> some View {
        Glyph("trash", events.count == 1 ? "Удалить прослушивание" : "Удалить сессию", side: 30) {
            removal = Removal(ids: Set(events.map(\.id)), label: label)
        }
    }

    private func historyRow(_ event: Listen) -> some View {
        let date = event.started.formatted(date: .abbreviated, time: .shortened)
        let track = store.catalog.byID[event.trackID]
        return HStack {
            if let track {
                eventRow(track, detail: date + (event.repeated ? " • Повтор" : ""),
                         time: clockText(event.seconds)) { store.player.play([track], at: 0) }
            } else {
                HStack {
                    Text("Трек вне медиатеки • " + date)
                    Spacer()
                    Text(clockText(event.seconds))
                }.foregroundStyle(Color.muted).padding(10)
            }
            trash([event], label: (track?.title ?? "Трек вне медиатеки") + " • " + date)
        }
    }

    func metric(_ label: String, _ amount: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).foregroundStyle(Color.muted).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.7)
            Text(amount).font(.system(size: 23, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: RiffLayout.panelRadius))
    }

    func week(_ stats: HistoryStats) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let maxTime = max(1, days.map { stats.days[$0] ?? 0 }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            Text("За последние 7 дней").font(.system(size: 17, weight: .bold))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.self) { day in
                    let value = stats.days[day] ?? 0
                    VStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 4).fill(value > 0 ? Color.greenRI : Color.white.opacity(0.14))
                            .frame(height: max(3, value / maxTime * 62))
                        Text(day.formatted(.dateTime.day().month(.twoDigits))).font(.system(size: 11)).foregroundStyle(Color.muted)
                    }.frame(maxWidth: .infinity).help(durationText(value))
                }
            }
        }.padding(RiffLayout.panelInset).background(Color.raised, in: RoundedRectangle(cornerRadius: RiffLayout.panelRadius))
    }

    func eventRow(_ t: Track, detail: String, time: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Art(key: t.artwork, size: 42)
                TrackSummary(t.title + " • " + t.artist, detail: detail, style: .history)
                Spacer()
                Text(time).foregroundStyle(Color.muted).monospacedDigit().fixedSize()
            }.padding(RiffLayout.trackInset)
        }.buttonStyle(HoverButton()).contextMenu { TrackActions(track: t) }
    }
}
