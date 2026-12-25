import Foundation
import Observation
import AppState
import RiffvelioDomain

@Observable final class MusicProfile: ListeningReport, @unchecked Sendable {
    struct Entry: Identifiable, Equatable {
        let id: String
        let seconds: Double
    }

    var listeningTime = [String: Double]()
    var total = 0.0
    var tagged = 0.0
    var hours = Array(repeating: 0.0, count: 24)
    var artists = [Entry]()
    var genres = [Entry]()
    var tracks = [Track]()
    var periods = [[Entry]]()
    @ObservationIgnored private var byArtist = [String: Double]()
    @ObservationIgnored private var byGenre = [String: Double]()
    @ObservationIgnored private var byPeriod = Array(repeating: [String: Double](), count: 4)
    private let start: Date
    private let end: Date
    private(set) var trackIDs = Set<String>()
    @ObservationIgnored private var soundGroup = [String: Int]()
    private(set) var soundSeconds = [Double]()

    func setSoundGroups(_ groups: [SoundProfile.Group]) {
        soundGroup.removeAll(keepingCapacity: true)
        for (index, group) in groups.enumerated() {
            for id in group.ids { soundGroup[id] = index }
        }
        soundSeconds = groups.map { $0.duration(in: listeningTime) }
    }

    var peak: Int? { hours.indices.max { hours[$0] < hours[$1] } }

    static func tags(_ genre: String) -> Set<String> {
        Set(genre.split { ",;/".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    init(history: [Listen], catalog: Catalog, days: Int, now: Date = Date(), calendar: Calendar = .current) {
        end = now
        start = days == 0 ? Date.distantPast :
            calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) ?? now
        var totals = [String: Double]()
        var hourly = Array(repeating: 0.0, count: 24)
        var duration = 0.0, withTags = 0.0
        var tagsByGenre = [String: Set<String>]()
        for event in history where event.started >= start && event.started <= now &&
            event.seconds.isFinite && event.seconds > 0 {
            let time = event.seconds
            let hour = calendar.component(.hour, from: event.started)
            duration += time
            hourly[hour] += time
            guard let track = catalog.byID[event.trackID] else { continue }
            totals[track.id, default: 0] += time
            if !track.artist.isEmpty {
                byArtist[track.artist, default: 0] += time
                byPeriod[hour / 6][track.artist, default: 0] += time
            }
            let tags = tagsByGenre[track.genre] ?? Self.tags(track.genre)
            tagsByGenre[track.genre] = tags
            if !tags.isEmpty {
                withTags += time
                for tag in tags { byGenre[tag, default: 0] += time / Double(tags.count) }
            }
        }
        total = duration
        tagged = withTags
        hours = hourly
        listeningTime = totals
        trackIDs = Set(totals.keys)
        artists = Self.top(byArtist)
        genres = Self.top(byGenre)
        tracks = Self.top(listeningTime).compactMap { catalog.byID[$0.id] }
        periods = byPeriod.map(Self.top)
    }

    private static func ranked(_ entries: [Entry]) -> [Entry] {
        Array(entries.sorted {
            $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds
        }.prefix(5))
    }

    private static func top(_ totals: [String: Double]) -> [Entry] {
        ranked(totals.map { Entry(id: $0.key, seconds: $0.value) })
    }

    // Only the updated entry can enter the top five when its duration increases.
    private static func promote(_ id: String, seconds: Double, in entries: [Entry]) -> [Entry] {
        ranked(entries.filter { $0.id != id } + [Entry(id: id, seconds: seconds)])
    }

    func apply(_ progress: ListeningProgress, catalog: Catalog, calendar: Calendar) {
        let event = progress.event
        guard event.started >= start, event.started <= end else { return }
        let hour = calendar.component(.hour, from: event.started)
        let time = progress.seconds
        total += time
        hours[hour] += time
        guard let track = catalog.byID[event.trackID] else { return }
        listeningTime[track.id, default: 0] += time
        if let index = soundGroup[track.id] { soundSeconds[index] += time }
        let candidates = tracks.filter { $0.id != track.id } + [track]
        tracks = candidates.sorted {
            let lhs = listeningTime[$0.id, default: 0], rhs = listeningTime[$1.id, default: 0]
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }.prefix(5).map { $0 }
        let artist = track.artist
        if !artist.isEmpty {
            byArtist[artist, default: 0] += time
            artists = Self.promote(artist, seconds: byArtist[artist, default: 0], in: artists)
            let slot = hour / 6
            byPeriod[slot][artist, default: 0] += time
            periods[slot] = Self.promote(artist, seconds: byPeriod[slot][artist, default: 0], in: periods[slot])
        }
        let tags = Self.tags(track.genre)
        if !tags.isEmpty { tagged += time }
        for tag in tags {
            byGenre[tag, default: 0] += time / Double(tags.count)
            genres = Self.promote(tag, seconds: byGenre[tag, default: 0], in: genres)
        }
    }
}
