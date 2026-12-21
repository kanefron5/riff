import Foundation
import RiffDomain

struct MusicProfile {
    struct Entry: Identifiable {
        let id: String
        let seconds: Double
    }

    var listeningTime = [String: Double]()
    var total = 0.0
    var tagged = 0.0
    var hours = Array(repeating: 0.0, count: 24)
    var artists: [Entry]
    var genres: [Entry]
    var tracks: [Track]
    var periods: [[Entry]]
    var peak: Int? { hours.indices.max { hours[$0] < hours[$1] } }

    static func tags(_ genre: String) -> Set<String> {
        Set(genre.split { ",;/".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    init(history: [Listen], catalog: Catalog, days: Int, now: Date = Date(), calendar: Calendar = .current) {
        let start = days == 0 ? Date.distantPast :
            calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) ?? now
        var byArtist = [String: Double]()
        var byGenre = [String: Double]()
        var byPeriod = Array(repeating: [String: Double](), count: 4)
        for event in history where event.started >= start && event.started <= now &&
            event.seconds.isFinite && event.seconds > 0 {
            let time = event.seconds
            let hour = calendar.component(.hour, from: event.started)
            total += time
            hours[hour] += time
            guard let track = catalog.byID[event.trackID] else { continue }
            listeningTime[track.id, default: 0] += time
            if !track.artist.isEmpty {
                byArtist[track.artist, default: 0] += time
                byPeriod[hour / 6][track.artist, default: 0] += time
            }
            let tags = Self.tags(track.genre)
            if !tags.isEmpty {
                tagged += time
                for tag in tags { byGenre[tag, default: 0] += time / Double(tags.count) }
            }
        }
        func top(_ totals: [String: Double]) -> [Entry] {
            Array(totals.map { Entry(id: $0.key, seconds: $0.value) }.sorted {
                $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds
            }.prefix(5))
        }
        artists = top(byArtist)
        genres = top(byGenre)
        tracks = top(listeningTime).compactMap { catalog.byID[$0.id] }
        periods = byPeriod.map(top)
    }
}
