import Accelerate
import Foundation

package struct AlbumPicks {
    package enum Period: Int {
        case night, morning, day, evening

        package init(_ date: Date, calendar: Calendar) {
            self = Period(rawValue: calendar.component(.hour, from: date) / 6) ?? .day
        }
    }

    package static func recentFirst(added: Date, now: Date) -> Bool {
        now.timeIntervalSince(added) < 24 * 3600
    }

    package let keys: [String]

    package static func rank(catalog: Catalog, history: [Listen], vectors: [String: [Float]], online: Set<String>,
                     now: Date, calendar: Calendar = .current, excluding: String? = nil) async throws -> Self {
        let period = Period(now, calendar: calendar)
        var contextual = [String: Float]()
        let (weights, penalty) = Taste.profile(catalog: catalog, history: history, now: now) { source, weight, date, _ in
            if case .listen(_, let id) = source, let date, Period(date, calendar: calendar) == period {
                contextual[id, default: 0] += weight
            }
        }
        func centers(_ scores: [String: Float]) -> [Taste.Cluster] {
            let samples = scores.filter { $0.value > 0 && vectors[$0.key] != nil }.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.prefix(512).compactMap { id, weight in vectors[id].map { ($0, min(10, weight)) } }
            return Taste.clusters(samples)
        }
        let overall = centers(weights)
        let local = centers(contextual)
        guard !overall.isEmpty || !local.isEmpty else { return Self(keys: []) }
        let blend = overall.isEmpty ? 1 : min(0.7, local.reduce(Float.zero) { $0 + $1.weight } / 8)
        func similarity(_ vector: [Float], _ groups: [Taste.Cluster]) -> Float {
            groups.reduce(Float.zero) { max($0, vDSP.dot(vector, $1.center)) }
        }

        var albums = [(key: String, artist: String, score: Float)]()
        for key in catalog.albumKeys where key != excluding {
            try Task.checkCancellation()
            guard let tracks = catalog.albums[key], let first = tracks.first,
                  tracks.allSatisfy({ online.contains($0.sourceID) }) else { continue }
            var scores = [Float]()
            for track in tracks {
                guard let vector = vectors[track.id] else { continue }
                let match = (1 - blend) * similarity(vector, overall) + blend * similarity(vector, local)
                let negative = min(0, weights[track.id, default: 0])
                scores.append(match - penalty[track.id, default: 0] + max(-0.5, negative * 0.1))
            }
            guard !scores.isEmpty else { continue }
            // Reward a consistent album as well as its strongest tracks.
            let mean = scores.reduce(0, +) / Float(scores.count)
            let best = scores.sorted(by: >).prefix(3)
            let score = (mean + best.reduce(0, +) / Float(best.count)) / 2
            if score > 0 { albums.append((key, first.creditedArtist, score)) }
        }
        albums.sort { $0.score == $1.score ? $0.key < $1.key : $0.score > $1.score }
        var seen = Set<String>()
        var distinct = [String]()
        var remaining = [String]()
        for album in albums {
            if seen.insert(album.artist.lowercased()).inserted {
                distinct.append(album.key)
            } else {
                remaining.append(album.key)
            }
            if distinct.count == 10 { break }
        }
        return Self(keys: Array((distinct + remaining).prefix(10)))
    }
}
