import RiffvelioLocalization
import Foundation
import AppState
import RiffvelioDomain

final class HistoryViewModel: ListeningReport, @unchecked Sendable {
    struct SessionHeader {
        let start: Date
        let ids: [String]
        var label: String {
            L("history.plays.summary", [String(describing: start.formatted(date: .abbreviated, time: .shortened)), String(describing: ids.count)])
        }
    }

    enum Row {
        case session(SessionHeader)
        case event(Listen)
    }

    let layoutID = UUID()
    private(set) var stats: HistoryStats
    private(set) var rows = [Row]()
    private(set) var heights = [CGFloat]()
    private(set) var height: CGFloat = 0
    private var positions = [String: Int]()
    private(set) var changedRow: Int?
    var count: Int { positions.count }

    init(history: [Listen], catalog: Catalog, days: Int, now: Date, calendar: Calendar) {
        let start = calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now))
        let events = days > 0 ? history.filter { $0.started >= (start ?? .distantPast) } : history
        stats = HistoryStats(events, calendar: calendar)
        for session in HistorySession.group(events) {
            guard let first = session.events.last else { continue }
            rows.append(.session(SessionHeader(start: first.started, ids: session.events.map(\.id))))
            heights.append(session.events.count > 1 ? 43 : 31)
            for event in session.events {
                positions[event.id] = rows.count
                rows.append(.event(event))
                heights.append(catalog.byID[event.trackID] == nil ? 40 : 57)
            }
        }
        height = heights.reduce(0, +)
    }

    func apply(_ progress: ListeningProgress, catalog: Catalog, calendar: Calendar) {
        let event = progress.event
        changedRow = positions[event.id]
        guard let index = changedRow else { return }
        rows[index] = .event(event)
        stats.totalSeconds += progress.seconds
        stats.perTrack[event.trackID]?.seconds += progress.seconds
        stats.days[calendar.startOfDay(for: event.started), default: 0] += progress.seconds
    }
}

struct HistorySession: Identifiable {
    let id: String
    private(set) var events: [Listen]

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
