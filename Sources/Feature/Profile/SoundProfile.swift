import RiffvelioLocalization
import Accelerate
import Foundation
import RiffvelioDomain

struct SoundProfile: Sendable {
    // Playback checkpoints only change the displayed durations, not the set of tracks to analyze.
    struct Input: Equatable {
        let ids: Set<String>
        let indexed: Int
        let catalog: UUID

        init(time: [String: Double], indexed: Int, catalog: UUID) {
            self.init(ids: Set(time.keys), indexed: indexed, catalog: catalog)
        }

        init(ids: Set<String>, indexed: Int, catalog: UUID) {
            self.ids = ids
            self.indexed = indexed
            self.catalog = catalog
        }
    }

    struct Card: Sendable {
        let title: String
        let artists: String
        let tracks: [Track]

        init(group: Group, catalog: Catalog) {
            tracks = group.ids.compactMap { catalog.byID[$0] }
            let tags = tracks.flatMap { MusicProfile.tags($0.genre) }
            let counts = Dictionary(grouping: tags, by: { $0 }).mapValues(\.count)
            let labels = counts.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.prefix(2).map(\.key)
            title = labels.isEmpty ? L("catalog.noGenre") : labels.joined(separator: " / ")
            var seen = Set<String>()
            artists = tracks.map(\.artist).filter { !$0.isEmpty && seen.insert($0).inserted }
                .prefix(3).joined(separator: " · ")
        }
    }

    struct Group: Sendable {
        let seconds: Double
        let ids: [String]

        func duration(in time: [String: Double]) -> Double {
            ids.reduce(0) { $0 + (time[$1] ?? 0) }
        }
    }
    let groups: [Group]
    let count: Int

    // Deterministic spherical k-means. Seed with the most played track and
    // expand only when another sound has enough distance from existing seeds.
    static func analyze(time: [String: Double], vectors: [String: [Float]]) async throws -> Self {
        let ids = time.keys.sorted { time[$0] == time[$1] ? $0 < $1 : time[$0]! > time[$1]! }
        let samples = ids.compactMap { id -> (id: String, vector: [Float], seconds: Double)? in
            guard let raw = vectors[id], raw.count == 1280, let unit = Taste.unit(raw) else { return nil }
            return (id, unit, time[id]!)
        }
        guard let first = samples.first else { return Self(groups: [], count: 0) }
        var centers = [first.vector]
        var distances = Array(repeating: Float(2), count: samples.count)
        while centers.count < 4, let last = centers.last {
            try Task.checkCancellation()
            for i in samples.indices {
                distances[i] = min(distances[i], 1 - vDSP.dot(samples[i].vector, last))
            }
            let scores = samples.indices.map { distances[$0] * Float(min(samples[$0].seconds / 60, 1)) }
            guard let next = scores.indices.max(by: { scores[$0] < scores[$1] }),
                  scores[next] > 0.28 else { break }
            centers.append(samples[next].vector)
        }
        var assignments = Array(repeating: -1, count: samples.count)
        for _ in 0..<12 {
            try Task.checkCancellation()
            var changed = false
            var sums = centers.map { _ in Array(repeating: Float.zero, count: 1280) }
            for (i, sample) in samples.enumerated() {
                let scores = centers.map { vDSP.dot(sample.vector, $0) }
                let index = scores.firstIndex(of: scores.max()!)!
                if assignments[i] != index { changed = true }
                assignments[i] = index
                let weight = Float(sample.seconds.squareRoot())
                sums[index] = vDSP.add(sums[index], vDSP.multiply(weight, sample.vector))
            }
            if !changed { break }
            for i in centers.indices { centers[i] = Taste.unit(sums[i]) ?? centers[i] }
        }
        var groups = [Group]()
        for index in centers.indices {
            let members = samples.indices.filter { assignments[$0] == index }
            guard !members.isEmpty else { continue }
            let ordered = members.map { i in
                (i, vDSP.dot(samples[i].vector, centers[index]))
            }.sorted { $0.1 > $1.1 }
            groups.append(Group(seconds: members.reduce(0) { $0 + samples[$1].seconds },
                                ids: ordered.map { samples[$0.0].id }))
        }
        return Self(groups: groups.sorted { $0.seconds > $1.seconds }, count: samples.count)
    }
}
