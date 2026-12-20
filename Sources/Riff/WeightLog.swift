import Foundation
import Observation

enum WeightSource: Hashable {
    case like(String), playlist(String, String), listen(String, String)

    var trackID: String {
        switch self {
        case .like(let id), .playlist(_, let id), .listen(_, let id): return id
        }
    }
}

@Observable final class WeightLog {
    struct Entry: Identifiable {
        let id = UUID()
        let title: String
        let date: Date?
        let reason: String
        let delta: Float
        let total: Float

        func matches(_ query: String) -> Bool {
            query.isEmpty || title.localizedStandardContains(query) || reason.localizedStandardContains(query)
        }
    }

    var enabled = UserDefaults.standard.bool(forKey: "developer.weights") {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "developer.weights")
            if !enabled {
                previous = nil
                changes = []
            }
        }
    }
    private(set) var changes = [Entry]()
    @ObservationIgnored private var previous: (Catalog, [Listen])?

    static func contributions(_ catalog: Catalog, _ history: [Listen]) -> [Entry] {
        var items = [(WeightSource, Float, Date?, String)]()
        let profile = Taste.profile(catalog: catalog, history: history) { key, value, date, reason in
            items.append((key, value, date, reason))
        }
        return items.map { key, value, date, reason in
            let id = key.trackID
            let title = catalog.byID[id].map { $0.artist + " · " + $0.title } ?? id
            return Entry(title: title, date: date, reason: reason, delta: value, total: profile.weights[id] ?? 0)
        }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    // Compare both profiles at the same instant to isolate actions from time decay.
    func update(_ catalog: Catalog, _ history: [Listen], now: Date = Date()) {
        defer { previous = (catalog, Array(history.prefix(5000))) }
        guard let (oldCatalog, oldHistory) = previous else { return }
        var old = [WeightSource:(Float,String)]()
        _ = Taste.profile(catalog: oldCatalog, history: oldHistory, now: now) { key, value, _, reason in
            old[key] = (value, reason)
        }
        var edits = [(WeightSource, Float, String)]()
        let profile = Taste.profile(catalog: catalog, history: history, now: now) { key, value, _, reason in
            let prior = old.removeValue(forKey: key)?.0 ?? 0
            if value != prior { edits.append((key, value - prior, reason)) }
        }
        for (key, (value, reason)) in old where value != 0 {
            let removal: String
            switch key {
            case .like: removal = "Убрано из избранного"
            case .playlist: removal = "Удаление · " + reason
            case .listen: removal = "Вышло из расчёта · " + reason
            }
            edits.append((key, -value, removal))
        }
        let rows = edits.prefix(1000).map { key, delta, reason in
            let id = key.trackID
            let track = catalog.byID[id] ?? oldCatalog.byID[id]
            return Entry(title: track.map { $0.artist + " · " + $0.title } ?? id,
                         date: now, reason: reason, delta: delta, total: profile.weights[id] ?? 0)
        }
        changes = Array((rows + changes).prefix(1000))
    }
}
