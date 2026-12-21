import Foundation
import AppState
import Observation
import RiffDomain

@Observable final class HistoryViewModel {
    var range = 0

    struct Key: Equatable {
        let history: UUID
        let catalog: UUID
        let range: Int
        let day: Date
    }

    enum Row {
        case session(HistorySession)
        case event(Listen)
    }

    struct Snapshot {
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

    private let cache = ListCache<Key, Snapshot>()

    func content(history: [Listen], revision: UUID, catalog: Catalog, selectedRange: Int? = nil,
                 now: Date = Date(), calendar: Calendar = .current) -> (Key, Snapshot) {
        let range = selectedRange ?? self.range
        let day = calendar.startOfDay(for: now)
        let key = Key(history: revision, catalog: catalog.revision, range: range, day: day)
        let snapshot = cache.value(for: key) {
            guard range > 0, let start = calendar.date(byAdding: .day, value: 1 - range, to: day) else {
                return Snapshot(history, catalog: catalog)
            }
            return Snapshot(history.filter { $0.started >= start }, catalog: catalog)
        }
        return (key, snapshot)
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
