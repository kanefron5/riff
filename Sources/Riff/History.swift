import RiffUI
import SwiftUI

struct HistoryView: View {
    @Environment(Store.self) var store
    @State private var range = 0

    private struct Removal {
        let ids: Set<String>
        let label: String
    }
    @State private var removal: Removal?

    private struct Key: Equatable {
        let history: UUID
        let catalog: UUID
        let range: Int
        let day: Date
    }

    private enum Row {
        case session(HistorySession)
        case event(Listen)
    }

    private struct Snapshot {
        let history: [Listen]
        let stats: HistoryStats
        let tracks: [Track]
        var rows = [Row]()
        var heights = [CGFloat]()
        var height: CGFloat = 0

        init(_ history: [Listen], catalog: Catalog) {
            self.history = history
            stats = HistoryStats(history)
            tracks = stats.topIDs.compactMap { catalog.byID[$0] }
            for session in HistorySession.group(history) {
                rows.append(.session(session))
                heights.append(session.events.count > 1 ? 43 : 31)
                for event in session.events {
                    rows.append(.event(event))
                    heights.append(catalog.byID[event.trackID] == nil ? 40 : 57)
                }
            }
            height = heights.reduce(0, +)
        }
    }

    @State private var cache = ListCache<Key, Snapshot>()

    var events: [Listen] {
        let calendar = Calendar.current
        guard range > 0, let start = calendar.date(byAdding: .day, value: 1 - range, to: calendar.startOfDay(for: Date())) else { return store.listens }
        return store.listens.filter { $0.started >= start }
    }
    var body: some View {
        let key = Key(history: store.historyRevision, catalog: store.catalog.revision,
                      range: range, day: Calendar.current.startOfDay(for: Date()))
        let snapshot = cache.value(for: key) { Snapshot(events, catalog: store.catalog) }
        let history = snapshot.history
        let stats = snapshot.stats
        let tracks = snapshot.tracks
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("История").font(.system(size: 32, weight: .heavy))
                    Spacer()
                    Menu {
                        Picker("Период", selection: $range) {
                            Text("За всё время").tag(0)
                            Text("7 дней").tag(7)
                            Text("30 дней").tag(30)
                            Text("365 дней").tag(365)
                        }.pickerStyle(.inline)
                    } label: {
                        Text(range == 0 ? "За всё время" : "\(range) дней")
                    }.fixedSize().handCursor()
                }
                HStack(spacing: 10) {
                    metric("Прослушано", durationText(stats.totalSeconds))
                    metric("Запуски", history.count.formatted())
                    metric("Повторы", stats.loops.formatted())
                }
                if !history.isEmpty {
                    if range == 0 || range >= 7 { week(stats) }
                    if !tracks.isEmpty {
                        Button { store.go(.replays) } label: {
                            HStack {
                                Text("На повторе").font(.system(size: 22, weight: .bold))
                                Image(systemName: "chevron.right").foregroundStyle(Color.muted)
                            }
                        }.padding(.top, 5)
                        VStack(spacing: 2) {
                            ForEach(Array(tracks.prefix(5).enumerated()), id: \.element.id) { index, t in
                                let count = stats.perTrack[t.id] ?? .init()
                                eventRow(t, detail: "Запусков \(count.times) • повторов \(count.loops)",
                                         time: durationText(count.seconds)) { store.player.play(tracks, at: index) }
                            }
                        }
                    }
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
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.background(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x45223b), .paneRI], startPoint: .top, endPoint: .bottom).frame(height: 275)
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

struct HistorySession: Identifiable {
    let id: String
    private(set) var events: [Listen]

    var label: String {
        let start = events.last!.started.formatted(date: .abbreviated, time: .shortened)
        return "\(start) • Запусков: \(events.count)"
    }

    // History is newest first. Only the time spent playing is persisted.
    static func group(_ history: [Listen]) -> [HistorySession] {
        var result: [HistorySession] = []
        var nextStart: Date?
        for event in history {
            if let nextStart, nextStart.timeIntervalSince(event.started) - event.seconds < 7200 {
                result[result.count - 1].events.append(event)
            } else {
                result.append(HistorySession(id: event.id, events: [event]))
            }
            nextStart = event.started
        }
        return result
    }
}
