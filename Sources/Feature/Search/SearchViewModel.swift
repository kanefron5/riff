import Foundation
import Observation
import RiffDomain

@MainActor @Observable final class SearchViewModel {
    private(set) var results = [Track]()
    private(set) var revision = UUID()
    private(set) var loading = false
    private(set) var completedQuery: String?

    private var request = UUID()

    func search(_ query: String, catalog: Catalog) async {
        let id = UUID()
        request = id
        loading = true
        defer { if request == id { loading = false } }
        guard let matches = await catalog.searchTracks(query), !Task.isCancelled, request == id else { return }
        results = matches
        completedQuery = query
        revision = UUID()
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
        let task = Task.detached(priority: .userInitiated) { self.matches(query) }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return Task.isCancelled ? nil : result
    }
}
