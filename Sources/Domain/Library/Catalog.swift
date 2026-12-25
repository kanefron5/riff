import RiffvelioLocalization
import Foundation

package enum Page: Hashable, Identifiable {
    case home, tracks, artists, albums, playlists, favorites, replays, history, profile, settings, developerSettings, search, releaseNews
    case artist(String), album(String), playlist(String)
    package var id: Self { self }

    package var name: String {
        switch self {
        case .home: return L("navigation.home")
        case .releaseNews: return L("releases.title")
        case .tracks: return L("all.tracks")
        case .artists: return L("artists")
        case .albums: return L("albums")
        case .playlists: return L("playlists")
        case .favorites: return L("favorite.tracks")
        case .replays: return L("on.repeat")
        case .history: return L("history")
        case .profile: return L("my.music.profile")
        case .settings: return L("settings.title")
        case .developerSettings: return L("settings.developer.title")
        case .search: return L("search")
        case .artist(let name): return name
        case .album: return L("catalog.album.title")
        case .playlist: return L("playlist.type")
        }
    }

    package var kind: String {
        switch self {
        case .album: return L("catalog.album.title")
        case .artist: return L("artist")
        case .favorites, .playlist, .replays: return L("playlist.type")
        default: return L("settings.library.title")
        }
    }

    package var isArtist: Bool { if case .artist = self { return true }; return false }
    package var isAlbum: Bool { if case .album = self { return true }; return false }
    package var playlistID: String? { if case .playlist(let id) = self { return id }; return nil }
}

extension Track {
    package var creditedArtist: String { albumArtist.isEmpty ? (artists.first ?? artist) : albumArtist }
    package var albumKey: String { keyForAlbum(primaryArtist: creditedArtist) }
    package func keyForAlbum(primaryArtist: String) -> String {
        (albumArtist.isEmpty ? primaryArtist : albumArtist).lowercased() + "\u{1f}" + album.lowercased()
    }
    // Preserve group names containing & or /, e.g. AC/DC.
    package var artists: [String] {
        guard artist.contains(",") || artist.contains(";") || artist.contains(" ") else { return [artist] }
        let names = artist.replacingOccurrences(of: #"(?i)\s+(?:feat\.?|ft\.?|featuring|при уч\.)\s+|\s*;\s*|,\s+"#,
            with: "\u{1f}", options: .regularExpression)
            .split(separator: "\u{1f}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return names.isEmpty ? [artist] : names
    }
    package static func albumOrder(_ a: Self, _ b: Self) -> Bool {
        if a.disc != b.disc { return a.disc < b.disc }
        if a.number != b.number { return a.number < b.number }
        return a.path.localizedStandardCompare(b.path) == .orderedAscending
    }
}

package struct Catalog: Sendable {
    package private(set) var revision = UUID()
    package private(set) var tracks: [Track]
    package private(set) var byID: [String:Track]
    package private(set) var favorites: [Track]
    package private(set) var playlists: [Playlist]
    package private(set) var albums: [String:[Track]]
    package private(set) var artists: [String:[Track]]
    package let albumKeys: [String]
    private let trackArtistNames: [String]
    private let albumArtistNames: [String]
    private var albumArtistTracks: [String:[Track]]
    package var albumArtistsOnly = false
    package var artistNames: [String] { albumArtistsOnly ? albumArtistNames : trackArtistNames }
    private let searchFields: [String:String]
    package let sourceCounts: [String:Int]

    package init(_ tracks: [Track] = [], _ playlists: [Playlist] = []) {
        searchFields = Dictionary(uniqueKeysWithValues: tracks.map {
            ($0.id, [$0.title, $0.artist, $0.album, $0.albumArtist, $0.genre, $0.path].joined(separator: " "))
        })
        self.tracks = tracks.sorted {
            $0.added == $1.added ? $0.path.localizedStandardCompare($1.path) == .orderedAscending : $0.added > $1.added
        }
        byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        favorites = tracks.filter { $0.liked != nil }.sorted { ($0.liked ?? .distantPast) > ($1.liked ?? .distantPast) }
        self.playlists = playlists
        var artists = [String:[Track]](), albums = [String:[Track]](), counts = [String:Int]()
        var artistNames = [String](), albumKeys = [String]()
        var albumArtistNames = [String]()
        var albumArtistTracks = [String:[Track]]()
        var credits = [String:[String]]()
        for t in self.tracks {
            if credits[t.artist] == nil { credits[t.artist] = t.artists }
            let names = credits[t.artist] ?? [t.artist]
            let primary = names.first ?? t.artist
            let credit = t.albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
            let owner = credit.isEmpty ? primary : credit
            if albumArtistTracks[owner] == nil { albumArtistNames.append(owner) }
            albumArtistTracks[owner, default: []].append(t)
            let key = t.keyForAlbum(primaryArtist: primary)
            if albums[key] == nil { albumKeys.append(key) }
            albums[key, default: []].append(t)
            var seen = Set<String>()
            for artist in names where seen.insert(artist).inserted {
                if artists[artist] == nil { artistNames.append(artist) }
                artists[artist, default: []].append(t)
            }
            counts[t.sourceID, default: 0] += 1
        }
        self.artists = artists
        self.albums = albums.mapValues { $0.sorted(by: Track.albumOrder) }
        self.trackArtistNames = artistNames
        self.albumArtistNames = albumArtistNames
        self.albumArtistTracks = albumArtistTracks
        self.albumKeys = albumKeys
        self.sourceCounts = counts
    }

    package mutating func updatePlaylist(_ id: String, with list: Playlist?) {
        if let index = playlists.firstIndex(where: { $0.id == id }) {
            if let list { playlists[index] = list }
            else { playlists.remove(at: index) }
        } else if let list {
            playlists.insert(list, at: 0)
        }
        revision = UUID()
    }

    package mutating func updateLike(_ id: String, liked: Date?) {
        guard var track = byID[id], track.liked != liked else { return }
        track.liked = liked
        byID[id] = track
        func replace(in items: inout [Track]) {
            if let index = items.firstIndex(where: { $0.id == id }) { items[index] = track }
        }
        replace(in: &tracks)
        replace(in: &albums[track.albumKey, default: []])
        let names = track.artists
        for name in Set(names) { replace(in: &artists[name, default: []]) }
        let credit = track.albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        let owner = credit.isEmpty ? (names.first ?? track.artist) : credit
        replace(in: &albumArtistTracks[owner, default: []])
        favorites.removeAll { $0.id == id }
        if let liked {
            let index = favorites.firstIndex { ($0.liked ?? .distantPast) < liked } ?? favorites.endIndex
            favorites.insert(track, at: index)
        }
        revision = UUID()
    }

    package func title(_ page: Page) -> String {
        switch page {
        case .album(let key): return albums[key]?.first?.album ?? page.name
        case .playlist(let id): return playlists.first(where: { $0.id == id })?.name ?? page.name
        default: return page.name
        }
    }

    package func albumsForArtist(_ name: String) -> [Page] {
        let keys = Set(items(.artist(name)).map(\.albumKey))
        return keys.sorted { lhs, rhs in
            let a = albums[lhs]?.first?.year ?? 0
            let b = albums[rhs]?.first?.year ?? 0
            return a == b ? lhs < rhs : a > b
        }.map(Page.album)
    }

    package func items(_ page: Page) -> [Track] {
        switch page {
        case .album(let key): return albums[key] ?? []
        case .artist(let name):
            // Keep guest links in track credits usable even when hidden from the list.
            if albumArtistsOnly, let tracks = albumArtistTracks[name] { return tracks }
            return artists[name] ?? []
        case .playlist(let id): return playlists.first(where: { $0.id == id })?.trackIDs.compactMap { byID[$0] } ?? []
        case .favorites: return favorites
        default: return tracks
        }
    }

    package func playbackItems(_ page: Page, stats: @autoclosure () -> HistoryStats) -> [Track] {
        page == .replays ? stats().topIDs.compactMap { byID[$0] } : items(page)
    }

    package func artworkKeys(for page: Page) -> [String] {
        var images = [String]()
        for track in items(page) {
            if let key = track.artwork, !images.contains(key) { images.append(key) }
            if images.count == 4 { break }
        }
        return images
    }

    package func matches(_ query: String) -> [Track] {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return tracks }
        var result = [Track]()
        for (index, track) in tracks.enumerated() {
            if index.isMultiple(of: 128), Task.isCancelled { return [] }
            guard let line = searchFields[track.id],
                  words.allSatisfy({ line.localizedStandardContains($0) }) else { continue }
            result.append(track)
        }
        return result
    }
}

package struct HistoryStats {
    package struct Count {
        package init() {}
        package var times = 0, loops = 0
        package var seconds = 0.0

        mutating func record(_ event: Listen) {
            times += 1
            if event.repeated { loops += 1 }
            seconds += event.seconds
        }
    }

    package static func count(for id: String, in listens: [Listen]) -> Count {
        var count = Count()
        for event in listens where event.trackID == id { count.record(event) }
        return count
    }

    package var perTrack = [String:Count]()
    package var totalSeconds = 0.0
    package var loops = 0
    package var topIDs: [String] = []
    package var days = [Date:Double]()

    package init(_ listens: [Listen], calendar: Calendar = .current) {
        var order = [String:Int]()
        for (i, event) in listens.enumerated() {
            if order[event.trackID] == nil { order[event.trackID] = i }
            perTrack[event.trackID, default: Count()].record(event)
            if event.repeated { loops += 1 }
            totalSeconds += event.seconds
            days[calendar.startOfDay(for: event.started), default: 0] += event.seconds
        }
        topIDs = perTrack.filter { $0.value.times > 1 || $0.value.loops > 0 }.sorted {
            if $0.value.times != $1.value.times { return $0.value.times > $1.value.times }
            return order[$0.key, default: 0] < order[$1.key, default: 0]
        }.map(\.key)
    }
}

package func clockText(_ value: Double) -> String {
    let s = value.isFinite ? Int(min(max(0, value), 1e9)) : 0
    return s >= 3600 ? String(format: "%d:%02d:%02d", s/3600, s/60%60, s%60) : String(format: "%d:%02d", s/60, s%60)
}

package func durationText(_ seconds: Double) -> String {
    let n = seconds.isFinite ? Int(min(max(0, seconds), 1e12)) : 0
    if n < 60 { return L("sec", [String(describing: n)]) }
    return n >= 3600 ? L("hr.min", [String(describing: n / 3600), String(describing: n / 60 % 60)]) : L("duration.minutes", [String(describing: n / 60)])
}

package func trackCount(_ n: Int) -> String {
    if RiffvelioLanguage.selected.locale.language.languageCode?.identifier == "en" {
        return n == 1 ? L("track.count.oneWithNumber", [String(describing: n)]) : L("track.count.many", [String(describing: n)])
    }
    let mod = n % 10
    if (11...14).contains(n % 100) { return L("track.count.many", [String(describing: n)]) }
    if mod == 1 { return L("track.count.oneWithNumber", [String(describing: n)]) }
    if (2...4).contains(mod) { return L("track.count.few", [String(describing: n)]) }
    return L("track.count.many", [String(describing: n)])
}
