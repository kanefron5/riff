import RiffvelioLocalization
import Accelerate
import Foundation

package enum Mix: Equatable, Codable {
    case wave, waveDiscovery, radio(String), continuation

    package var isWave: Bool { self == .wave || self == .waveDiscovery }

    package var title: String {
        switch self {
        case .wave, .waveDiscovery: return L("wave.title")
        case .radio: return L("track.radio")
        case .continuation: return L("continuous.music")
        }
    }
}

package enum Taste {
    package static func unit(_ vector: [Float]) -> [Float]? {
        let norm = sqrt(vDSP.dot(vector, vector))
        return norm.isFinite && norm > 0 ? vDSP.divide(vector, norm) : nil
    }

    package struct Cluster {
        var sum: [Float]
        var center: [Float]
        var weight: Float
    }

    // Online spherical clustering. Preserve several independent directions of taste.
    package static func clusters(_ examples: [([Float],Float)]) -> [Cluster] {
        var groups = [Cluster]()
        for (vector, weight) in examples {
            let scores = groups.map { vDSP.dot(vector, $0.center) }
            let scaled = vDSP.multiply(weight, vector)
            if let i = scores.indices.max(by: { scores[$0] < scores[$1] }),
               scores[i] >= 0.72 || groups.count >= 8 {
                groups[i].sum = vDSP.add(groups[i].sum, scaled)
                groups[i].center = unit(groups[i].sum) ?? vector
                groups[i].weight += weight
            } else {
                groups.append(Cluster(sum: scaled, center: vector, weight: weight))
            }
        }
        return groups
    }

    package static func profile(catalog: Catalog, history: [Listen], now: Date = Date(),
                        report: ((WeightSource, Float, Date?, String) -> Void)? = nil)
        -> (weights: [String:Float], agePenalty: [String:Float]) {
        var weights = [String:Float](), agePenalty = [String:Float]()
        for track in catalog.tracks where track.liked != nil {
            weights[track.id] = 4
            report?(.like(track.id), 4, track.liked, L("added.to.favorites"))
        }
        for list in catalog.playlists {
            for id in list.trackIDs {
                weights[id, default: 0] += 1
                report?(.playlist(list.id, id), 1, nil, L("playlist.titleWithName", [String(describing: list.name)]))
            }
        }
        for event in history.prefix(5000) {
            let id = event.trackID
            let age = Float(max(0, now.timeIntervalSince(event.started)) / 86400)
            let fraction = Float(min(1,event.seconds / max(1,catalog.byID[id]?.duration ?? 180)))
            let skip = event.skipped || (event.seconds < 15 && fraction < 0.2)
            let signal: Float = skip ? -2 : fraction * (event.repeated ? 3 : 1.5) + (event.manual ? 0.6 : 0)
            let value = signal * exp(-age/90)
            weights[id, default: 0] += value
            if let report {
                var reason = event.skipped ? L("skip") : skip ? L("short.listen") :
                    event.repeated ? L("player.repeat.title") : L("history.listen.event")
                if event.manual && !skip { reason += L("manually") }
                reason += L("s", [String(describing: Int(event.seconds)), String(describing: Int(fraction * 100))])
                report(.listen(event.id, id), value, event.started, reason)
            }
            if agePenalty[id] == nil { agePenalty[id] = 0.22 * exp(-age/2) }
        }
        return (weights, agePenalty)
    }

    package static func rank(_ mode: Mix, catalog: Catalog, vectors: [String:[Float]], online: Set<String>,
                     history: [Listen], recent: [Track], discover: Bool = false, jitter: () -> Float = { .random(in: 0...1) }) -> [Track] {
        let (weights, agePenalty) = profile(catalog: catalog, history: history)
        let examples = weights.sorted { $0.value > $1.value }.prefix(512).compactMap { id, weight -> ([Float],Float)? in
            guard weight > 0, let vector = vectors[id] else { return nil }
            return (vector, min(10, weight))
        }
        let groups = clusters(examples)
        let total = groups.reduce(Float.zero) { $0 + sqrt($1.weight) }
        var pick = jitter() * total
        let focus = groups.first { pick -= sqrt($0.weight); return pick <= 0 }
        let session = recent.reversed().compactMap { vectors[$0.id] }.prefix(4).enumerated().map {
            ($0.element, pow(Float(0.5), Float($0.offset + 1)))
        }
        var seed: [Float]?
        if case .radio(let id) = mode {
            guard let vector = vectors[id] else { return [] }
            seed = vector
        }
        var last = [String:Int]()
        for (i,t) in recent.reversed().enumerated() where last[t.id] == nil { last[t.id] = i }
        if recent.isEmpty {
            for (i,event) in history.prefix(12).enumerated() where last[event.trackID] == nil {
                last[event.trackID] = i + 1
            }
        }
        let artists = Set(recent.suffix(3).map { $0.artist.lowercased() })
        let candidates = catalog.tracks.filter { online.contains($0.sourceID) && vectors[$0.id] != nil }
        let cooldown = min(60, max(1, candidates.count * 2 / 3))
        let playCounts: [String: Int] = mode == .waveDiscovery
            ? history.prefix(5000).reduce(into: [:]) { counts, event in
                if !event.skipped && event.seconds >= 30 { counts[event.trackID, default: 0] += 1 }
            } : [:]
        var scores = [(Track,Float)]()
        var alternatives = [(track: Track, similarity: Float)]()
        for t in candidates {
            guard let v = vectors[t.id], last[t.id] != 0 else { continue }
            var score: Float
            if let seed {
                score = vDSP.dot(seed,v) + 0.05 * jitter()
            } else {
                let affinity = groups.reduce(Float.zero) { max($0,vDSP.dot($1.center,v)) }
                let context = session.reduce(Float.zero) { $0 + vDSP.dot($1.0,v) * $1.1 }
                if discover, mode != .waveDiscovery, (last[t.id] ?? cooldown) >= cooldown,
                   weights[t.id, default: 0] >= 0, t.liked == nil,
                   !artists.contains(t.artist.lowercased()) {
                    let similarity = groups.isEmpty ? context : affinity
                    alternatives.append((t, similarity))
                }
                let profile = affinity * 0.4 + (focus.map { vDSP.dot($0.center,v) } ?? 0) * 0.6
                score = mode.isWave ? profile + context * 0.35 : context * 1.6 + profile * 0.35
                score += 0.18 * jitter()
                if mode == .waveDiscovery {
                    let weight = weights[t.id, default: 0]
                    score += min(0, max(-0.5, weight * 0.05))
                    if t.liked != nil { score -= 0.35 }
                    let plays = playCounts[t.id, default: 0]
                    score -= min(0.45, Float(plays) * 0.06)
                } else {
                    score += min(0.15, max(-0.5, weights[t.id, default: 0] * 0.05))
                }
            }
            if artists.contains(t.artist.lowercased()) { score -= 0.18 }
            score -= agePenalty[t.id, default: 0]
            if let distance = last[t.id], distance < cooldown { score -= 5 + Float(cooldown-distance) }
            scores.append((t,score))
        }
        let sorted = scores.sorted { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 > $1.1 }
        let ranked: [Track]
        if case .radio = mode {
            ranked = radioOrder(sorted, recent: recent)
        } else {
            ranked = sorted.map { $0.0 }
        }
        guard !alternatives.isEmpty else { return ranked }
        alternatives.sort { $0.similarity < $1.similarity }
        let pool = alternatives.prefix((alternatives.count + 1) / 2)
        let discoveries = pool.map { item in
            (item.track, jitter() - (agePenalty[item.track.id] ?? 0))
        }.sorted { $0.1 > $1.1 }.map { $0.0 }
        let ids = Set(discoveries.map { $0.id })
        return discoveries + ranked.filter { !ids.contains($0.id) }
    }

    // Diversify the first radio batch while retaining similarity within each artist.
    private static func radioOrder(_ sorted: [(Track, Float)], recent: [Track]) -> [Track] {
        func artist(_ track: Track) -> String {
            let name = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return name.isEmpty ? "id:\(track.id)" : "artist:\(name)"
        }
        var groups = [String: [(Track, Float)]]()
        for item in sorted { groups[artist(item.0), default: []].append(item) }
        var offsets = [String: Int]()
        var previous = recent.suffix(4).map(artist)
        var selected = [Track]()
        for _ in 0..<min(24, sorted.count) {
            let last = previous.last
            let consecutive = previous.suffix(2).count == 2 && previous.suffix(2).allSatisfy { $0 == last }
            let available = groups.keys.filter { (offsets[$0] ?? 0) < groups[$0]!.count }
            let alternatives = available.filter { !consecutive || $0 != last }
            let eligible = alternatives.isEmpty ? available : alternatives
            var best: String?
            var bestScore = -Float.infinity
            for name in eligible {
                let item = groups[name]![offsets[name] ?? 0]
                let repeats = previous.suffix(4).filter { $0 == name }.count
                let score = item.1 - Float(repeats) * 0.18
                if score > bestScore || (score == bestScore && item.0.id < (best.map { groups[$0]![offsets[$0] ?? 0].0.id } ?? "")) {
                    best = name
                    bestScore = score
                }
            }
            guard let name = best else { break }
            let index = offsets[name] ?? 0
            selected.append(groups[name]![index].0)
            offsets[name] = index + 1
            previous.append(name)
            if previous.count > 4 { previous.removeFirst() }
        }
        let ids = Set(selected.map(\.id))
        return selected + sorted.lazy.map { $0.0 }.filter { !ids.contains($0.id) }
    }
}
