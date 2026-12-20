import Foundation
import AppState
import Observation
import RiffDomain

@Observable final class CollectionViewModel {
    var genre: String?
    var sort = TrackSortOrder.original
    var filter = ""

    struct Key: Equatable {
        let catalog: UUID
        let albumArtistsOnly: Bool
        let page: Page
        let history: UUID?
        let search: UUID
        let genre: String?
        let filter: String
        let sort: TrackSortOrder
    }

    private let cache = ListCache<Key, (HistoryStats, CollectionContent)>()

    func content(page: Page, catalog: Catalog, history: [Listen], historyRevision: UUID,
                 search: [Track], revision: UUID) -> (Key, HistoryStats, CollectionContent) {
        let key = Key(catalog: catalog.revision, albumArtistsOnly: catalog.albumArtistsOnly, page: page,
                      history: page == .replays || page.isArtist ? historyRevision : nil,
                      search: revision, genre: genre, filter: filter, sort: sort)
        let (stats, content) = cache.value(for: key) {
            let stats = HistoryStats(key.history == nil ? [] : history)
            let items = page == .search ? search : catalog.playbackItems(page, stats: stats)
            return (stats, CollectionContent(items: items, page: page, genre: genre, filter: filter, sort: sort))
        }
        return (key, stats, content)
    }
}
