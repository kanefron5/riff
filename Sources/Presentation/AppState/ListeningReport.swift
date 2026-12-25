import Foundation
import Observation
import RiffvelioDomain

// A duration increase leaves play counts and order unchanged. An older
// listen can still join the next session if it crosses the two-hour gap.
package struct ListeningProgress: Sendable {
    let previous: UUID
    package let event: Listen
    package let seconds: Double

    package init?(previous: UUID, old: Listen, event: Listen, newer: Date?) {
        guard old.id == event.id, old.trackID == event.trackID, old.started == event.started,
              old.repeated == event.repeated, old.seconds > 0, event.seconds.isFinite,
              event.seconds >= old.seconds else { return nil }
        if let newer {
            let gap = newer.timeIntervalSince(old.started)
            guard (gap - old.seconds < 7200) == (gap - event.seconds < 7200) else { return nil }
        }
        self.previous = previous
        self.event = event
        seconds = event.seconds - old.seconds
    }
}

package struct ReportKey: Equatable, Sendable {
    package let history: UUID
    let catalog: UUID
    let days: Int
    let day: Date

    @MainActor package init(store: Store, days: Int, now: Date) {
        history = store.historyRevision
        catalog = store.catalog.revision
        self.days = days
        day = Calendar.current.startOfDay(for: now)
    }

    private func samePeriod(as other: Self) -> Bool {
        catalog == other.catalog && days == other.days && day == other.day
    }

    func follows(_ previous: Self, progress: ListeningProgress) -> Bool {
        progress.previous == previous.history && samePeriod(as: previous)
    }
}

package protocol ListeningReport: AnyObject, Sendable {
    init(history: [Listen], catalog: Catalog, days: Int, now: Date, calendar: Calendar)
    func apply(_ progress: ListeningProgress, catalog: Catalog, calendar: Calendar)
}

@MainActor @Observable
package final class ReportModel<Value: ListeningReport> {
    package init() {}
    @ObservationIgnored private var requested: ReportKey?
    package private(set) var value: Value?
    package private(set) var key: ReportKey?

    package func update(_ input: ReportKey, store: Store, now: Date = Date()) async {
        guard !Task.isCancelled, input.history == store.historyRevision,
              input.catalog == store.catalog.revision else { return }
        requested = input
        guard key != input else { return }
        let calendar = Calendar.current
        if let key, let value, let progress = store.listeningProgress, input.follows(key, progress: progress) {
            value.apply(progress, catalog: store.catalog, calendar: calendar)
            self.key = input
            return
        }
        let result = await Task.detached(priority: .userInitiated) { [history = store.listens, catalog = store.catalog] in
            Value(history: history, catalog: catalog, days: input.days, now: now, calendar: calendar)
        }.value
        guard !Task.isCancelled, requested == input, input.history == store.historyRevision,
              input.catalog == store.catalog.revision else { return }
        value = result
        key = input
    }
}
