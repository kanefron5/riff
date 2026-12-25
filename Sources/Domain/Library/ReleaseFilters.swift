import RiffvelioLocalization
import Foundation

package enum ReleaseSearchDepth {
    package static let choices = [1, 3, 5, 10]
    package static let standard = 1
    package static func validated(_ years: Int) -> Int { choices.contains(years) ? years : standard }
    package static func title(_ years: Int) -> String {
        switch years {
        case 1: return L("1.year")
        case 3: return L("3.years")
        default: return L("years", [String(describing: years)])
        }
    }
}

package enum ReleaseKind: String, CaseIterable, Hashable, Sendable {
    case album = "Album"
    case single = "Single"

    package var title: String {
        switch self {
        case .album: return L("albums")
        case .single: return L("singles")
        }
    }
}

package enum ReleaseTimeWindow: String, CaseIterable, Hashable, Sendable {
    package var title: String {
        switch self {
        case .all: return L("releases.period.all")
        case .year: return L("past.year")
        case .month: return L("past.month")
        }
    }

    case all
    case year
    case month

    package func start(now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .all: return nil
        case .year: return calendar.date(byAdding: .year, value: -1, to: now)
        case .month: return calendar.date(byAdding: .month, value: -1, to: now)
        }
    }

    package func includes(_ date: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let start = start(now: now, calendar: calendar) else { return true }
        return ReleaseDate.includes(date, since: start, through: now, calendar: calendar)
    }
}

package enum ReleaseDate {
    private static func key(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 1, c.day ?? 1)
    }

    package static func includes(_ date: String, since start: Date, through end: Date,
                                  calendar: Calendar = .current) -> Bool {
        let parts = date.split(separator: "-")
        guard let year = parts.first, year.count == 4, let y = Int(year) else { return false }
        let month = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
        let day = parts.count > 2 ? Int(parts[2]) ?? 1 : 1
        let normalized = String(format: "%04d-%02d-%02d", y, month, day)
        return normalized >= key(start, calendar: calendar) && normalized <= key(end, calendar: calendar)
    }
}
