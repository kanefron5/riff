import RiffvelioLocalization
import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct HistoryView: View {
    let days: Int
    package init(days: Int) { self.days = days }

    @State private var day = Date()
    @Environment(Store.self) var store
    @State private var model = ReportModel<HistoryViewModel>()

    private struct Removal {
        let ids: Set<String>
        let label: String
    }
    @State private var removal: Removal?

    package var body: some View {
        let key = ReportKey(store: store, days: days, now: store.fixedDisplayDate ?? day)
        Group {
            if let snapshot = model.value, let revision = model.key {
                content(snapshot, revision: revision)
            } else {
                ProgressView()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in day = Date() }
        .task(id: key) { await model.update(key, store: store) }
    }

    private func content(_ snapshot: HistoryViewModel, revision: ReportKey) -> some View {
        let stats = snapshot.stats
        return VStack(alignment: .leading, spacing: 18) {
            if snapshot.count > 0 {
                HStack(spacing: 10) {
                    if !store.recommendations {
                        MetricCard(L("history.listened.title"), durationText(stats.totalSeconds))
                    }
                    MetricCard(L("history.plays.title"), snapshot.count.formatted())
                    MetricCard(L("repeats"), stats.loops.formatted())
                    Button { store.go(.replays) } label: {
                        Label(L("on.repeat"), systemImage: "repeat")
                    }.handCursor()
                }
                week(stats)
                Text(L("recent.listens")).font(.system(size: 22, weight: .bold)).padding(.top, 5)
                ReusableTable(version: snapshot.layoutID, count: snapshot.rows.count, height: 57,
                              embedded: true, heights: snapshot.heights,
                              rowUpdate: snapshot.changedRow.map { TableRowUpdate(index: $0, revision: revision.history) }) { index in
                    switch snapshot.rows[index] {
                    case .session(let session):
                        HStack {
                            Text(session.label).font(.headline)
                            Spacer()
                            if session.ids.count > 1 {
                                trash(session.ids, label: session.label)
                            }
                        }.padding(.top, 12).foregroundStyle(Color.muted)
                    case .event(let event):
                        historyRow(event).id(event.id)
                    }
                }.frame(height: snapshot.height)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 46, weight: .light)).foregroundStyle(Color.muted)
                    Text(L("no.listens.yet")).font(.system(size: 21, weight: .bold))
                    Text(L("tracks.listening.time.and.repeats"))
                        .foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    Chip(title: L("all.tracks"), active: true) { store.go(.tracks) }.padding(.top, 8)
                }.padding(.top, 58).frame(maxWidth: .infinity)
            }
        }
        .alert(removal?.ids.count == 1 ? L("history.deleteListen.confirm") : L("history.deleteSession.confirm"),
               isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
               presenting: removal) { selection in
            Button(L("delete"), role: .destructive) { store.deleteListens(selection.ids) }
            Button(L("cancel"), role: .cancel) {}
        } message: { selection in
            Text(L("the.selected.entries.will.be", [String(describing: selection.label), String(describing: selection.ids.count)]))
        }
    }

    private func trash(_ ids: [String], label: String) -> some View {
        Glyph("trash", ids.count == 1 ? L("history.deleteListen.action") : L("history.deleteSession.action"), side: 30) {
            removal = Removal(ids: Set(ids), label: label)
        }
    }

    private func historyRow(_ event: Listen) -> some View {
        let date = event.started.formatted(date: .abbreviated, time: .shortened)
        let track = store.catalog.byID[event.trackID]
        return HStack {
            if let track {
                eventRow(track, detail: date + (event.repeated ? L("history.repeat.suffix") : ""),
                         time: clockText(event.seconds)) { store.player.play([track], at: 0) }
            } else {
                HStack {
                    Text(L("track.outsideLibrary.prefix") + date)
                    Spacer()
                    Text(clockText(event.seconds))
                }.foregroundStyle(Color.muted).padding(10)
            }
            trash([event.id], label: (track?.title ?? L("track.outsideLibrary")) + " • " + date)
        }
    }

    func week(_ stats: HistoryStats) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: store.displayDate)
        let days = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let values = days.map { stats.days[$0] ?? 0 }
        let peak = values.max() ?? 0
        let locale = RiffvelioLanguage.selected.locale
        return ListeningChart(L("last.7.days"), detail: durationText(values.reduce(0, +)),
                              values: values, spacing: 8, label: { i in
            days[i].formatted(.dateTime.locale(locale).weekday(.wide).day().month(.wide)) + " · " + durationText(values[i])
        }) {
            HStack(spacing: 8) {
                ForEach(days.indices, id: \.self) { i in
                    let weekday = days[i].formatted(.dateTime.locale(locale).weekday(.abbreviated))
                    VStack(spacing: 5) {
                        Text(weekday.capitalized + " · " + days[i].formatted(.dateTime.day()))
                            .bold().foregroundStyle(values[i] == peak && peak > 0 ? Color.profileHighlight : .primary)
                        Text(values[i] > 0 ? durationText(values[i]) : L("0.min"))
                            .foregroundStyle(Color.muted).font(.callout)
                    }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
                }
            }
        }
    }

    func eventRow(_ t: Track, detail: String, time: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Art(key: t.artwork, size: 42)
                TrackSummary(t.title + " • " + t.artist, detail: detail, style: .history)
                Spacer()
                Text(time).foregroundStyle(Color.muted).monospacedDigit().fixedSize()
            }.padding(RiffvelioLayout.trackInset)
        }.buttonStyle(HoverButton()).contextMenu { TrackActions(track: t) }
    }
}
