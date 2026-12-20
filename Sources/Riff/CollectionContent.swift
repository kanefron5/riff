import Foundation

enum TrackSortOrder: String, CaseIterable {
    case original = "По умолчанию"
    case title = "По названию"
    case artist = "По исполнителю"
    case album = "По альбому"
    case duration = "По длительности"
    case added = "По дате добавления"
    func sort(_ input: [Track]) -> [Track] {
        switch self {
        case .original: return input
        case .title: return input.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return input.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .album: return input.sorted { a,b in
            a.albumKey == b.albumKey ? Track.albumOrder(a,b) : a.album.localizedStandardCompare(b.album) == .orderedAscending
        }
        case .duration: return input.sorted { $0.duration < $1.duration }
        case .added: return input.sorted { $0.added > $1.added }
        }
    }
}

struct CollectionContent {
    let items: [Track]
    let genres: [String]
    let shown: [Track]
    let previewCount: Int
    var collapsible: Bool { previewCount > 0 }

    init(items: [Track], page: Page, genre: String?, filter: String, sort: TrackSortOrder) {
        self.items = items
        genres = Set(items.map(\.genre).filter { !$0.isEmpty }).sorted()
        shown = sort.sort(items.filter { track in
            guard genre == nil || track.genre == genre else { return false }
            return filter.isEmpty || (track.title + " " + track.artist + " " + track.album)
                .localizedStandardContains(filter)
        })
        let limit = 5
        previewCount = page.isArtist && filter.isEmpty && shown.count > limit ? limit : 0
    }

    var duration: Double { items.reduce(0) { $0 + $1.duration } }

    func listeningTime(_ stats: HistoryStats) -> Double {
        items.reduce(0) { $0 + (stats.perTrack[$1.id]?.seconds ?? 0) }
    }
}

extension Catalog {
    func searchLinks(_ query: String) -> [Page] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let artists = artistNames.lazy.filter { $0.localizedStandardContains(text) }.prefix(5).map(Page.artist)
        let albums = albumKeys.lazy.filter { self.title(.album($0)).localizedStandardContains(text) }.prefix(5).map(Page.album)
        let lists = playlists.lazy.filter { $0.name.localizedStandardContains(text) }.prefix(5).map { Page.playlist($0.id) }
        return Array(artists) + Array(albums) + Array(lists)
    }

    func searchTracks(_ query: String) async -> [Track]? {
        try? await Task.sleep(for: .milliseconds(130))
        guard !Task.isCancelled else { return nil }
        let result = await Task.detached(priority: .userInitiated) { self.matches(query) }.value
        return Task.isCancelled ? nil : result
    }
}
