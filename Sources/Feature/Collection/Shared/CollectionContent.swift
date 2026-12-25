import Foundation
import RiffvelioDomain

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
