import Foundation
import AppState
import Observation
import RiffvelioDomain
import RiffvelioUI

@MainActor @Observable final class CollectionViewModel {
    private let entry: NavigationEntry
    init(entry: NavigationEntry) { self.entry = entry }
    convenience init() { self.init(entry: NavigationEntry(.home)) }
    var genre: String? {
        get { entry.genre }
        set { entry.genre = newValue }
    }
    var sort: TrackSortOrder {
        get { entry.sort }
        set { entry.sort = newValue }
    }
    var filter: String {
        get { entry.filter }
        set { entry.filter = newValue }
    }

    struct Key: Equatable {
        let catalog: UUID
        let albumArtistsOnly: Bool
        let page: Page
        let history: UUID?
        let search: UUID
        let genre: String?
        let filter: String
        let sort: TrackSortOrder

        func matchesExceptHistory(_ other: Self) -> Bool {
            catalog == other.catalog && albumArtistsOnly == other.albumArtistsOnly &&
            page == other.page && search == other.search && genre == other.genre &&
            filter == other.filter && sort == other.sort
        }
    }

    private(set) var layoutID = UUID()
    private(set) var snapshot: (Key, HistoryStats, CollectionContent)?
    private var requested: Key?

    @MainActor
    func update(page: Page, catalog: Catalog, history: [Listen], historyRevision: UUID,
                search: [Track], revision: UUID) async {
        let key = Key(catalog: catalog.revision, albumArtistsOnly: catalog.albumArtistsOnly, page: page,
                      history: page == .replays || page.isArtist ? historyRevision : nil,
                      search: revision, genre: genre, filter: filter, sort: sort)
        requested = key
        guard snapshot?.0 != key else { return }
        let task = Task.detached(priority: .userInitiated) {
            let stats = HistoryStats(key.history == nil ? [] : history)
            let items = page == .search ? search : catalog.playbackItems(page, stats: stats)
            guard !Task.isCancelled else { return nil as (Key, HistoryStats, CollectionContent)? }
            return (key, stats, CollectionContent(items: items, page: page, genre: key.genre,
                                                  filter: key.filter, sort: key.sort))
        }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: { task.cancel() }
        guard !Task.isCancelled, requested == key, let result else { return }
        if let previous = snapshot {
            let historyOnly = key.matchesExceptHistory(previous.0) && key.history != previous.0.history
            let sameRows = historyOnly && previous.2.shown == result.2.shown &&
                result.2.shown.allSatisfy {
                    previous.1.perTrack[$0.id]?.times == result.1.perTrack[$0.id]?.times
                }
            SwipeTrace.record("collection.snapshot historyOnly=\(historyOnly) sameRows=\(sameRows)")
            if !sameRows { layoutID = UUID() }
        } else {
            layoutID = UUID()
        }
        snapshot = result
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
