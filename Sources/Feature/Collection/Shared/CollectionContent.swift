import Foundation
import RiffDomain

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
    let activeGenre: String?
    var showsGenres: Bool { genres.count > 1 || activeGenre != nil }
    let shown: [Track]
    let previewCount: Int
    var collapsible: Bool { previewCount > 0 }

    init(items: [Track], page: Page, genre: String?, filter: String, sort: TrackSortOrder) {
        self.items = items
        let available = Set(items.map(\.genre).filter { !$0.isEmpty })
        genres = available.sorted()
        let selected = genre.flatMap { available.contains($0) ? $0 : nil }
        activeGenre = selected
        var filtered = [Track]()
        for (index, track) in items.enumerated() {
            if index.isMultiple(of: 128), Task.isCancelled { break }
            guard selected == nil || track.genre == selected else { continue }
            if filter.isEmpty || (track.title + " " + track.artist + " " + track.album)
                .localizedStandardContains(filter) { filtered.append(track) }
        }
        shown = Task.isCancelled ? [] : sort.sort(filtered)
        let limit = 5
        previewCount = page.isArtist && filter.isEmpty && shown.count > limit ? limit : 0
    }

    var duration: Double { items.reduce(0) { $0 + $1.duration } }

    func listeningTime(_ stats: HistoryStats) -> Double {
        items.reduce(0) { $0 + (stats.perTrack[$1.id]?.seconds ?? 0) }
    }
}
