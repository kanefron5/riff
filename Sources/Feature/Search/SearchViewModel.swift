import RiffvelioDiagnostics
import AppState
import Foundation
import Observation
import RiffvelioDomain

@MainActor @Observable final class SearchViewModel {
    private(set) var results = [Track]()
    private(set) var lyricIDs = Set<String>()
    private(set) var remoteIDs = Set<String>()
    private(set) var revision = UUID()
    private(set) var loading = false
    private(set) var completedQuery: String?
    private var request = UUID()

    func search(_ query: String, catalog: Catalog, store: Store) async {
        let trace = Diagnostics.shared.begin(.search)
        Diagnostics.shared.log(.debug, .searchStarted)
        let id = UUID()
        request = id
        remoteIDs = []
        loading = true
        defer { if request == id { loading = false } }
        guard let tags = await catalog.searchTracks(query), !Task.isCancelled, request == id else { return }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let local: [String]
        if text.isEmpty { local = []; trace.note(.read, outcome: .skipped) }
        else {
            do { local = try await trace.run(.read) { try await store.localLyricIDs(text) } }
            catch { local = [] }
        }
        guard !Task.isCancelled, request == id else { return }
        let tagIDs = Set(tags.map(\.id))
        let localSet = Set(local)
        let byID = Dictionary(uniqueKeysWithValues: catalog.tracks.map { ($0.id, $0) })
        var combined = tags + local.compactMap { tagIDs.contains($0) ? nil : byID[$0] }
        results = combined
        lyricIDs = localSet.subtracting(tagIDs)
        completedQuery = query
        revision = UUID()
        Diagnostics.shared.log(.debug, .searchFinished, metrics: [.count: combined.count])

        guard store.onlineLyricSearch, text.count >= 3 else { return }
        // Avoid sending successive keystrokes to the service.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled, request == id, store.onlineLyricSearch else { return }
        let hits: [LyricSearchHit]
        do { hits = try await trace.run(.request) { try await store.remoteLyricHits(text) } }
        catch { hits = [] }
        guard !Task.isCancelled, request == id, store.onlineLyricSearch else { return }
        let existing = Set(combined.map(\.id))
        let remote = catalog.matchLyricHits(hits).filter { !existing.contains($0.id) }
        combined += remote
        results = combined
        lyricIDs.formUnion(remote.map(\.id))
        remoteIDs = Set(remote.map(\.id))
        revision = UUID()
    }
}

extension Catalog {
    func matchLyricHits(_ hits: [LyricSearchHit]) -> [Track] {
        func normalized(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        // Genius often appends a translation or transliteration in parentheses.
        // Keep version labels so a live recording never matches the studio track.
        func withoutTranslation(_ value: String) -> String {
            var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let versionWords = ["live", "remix", "cover", "acoustic", "instrumental", "demo",
                                "version", "edit", "remaster", "karaoke", "концерт", "ремикс", "версия"]
            while result.last == ")", let opening = result.lastIndex(of: "(") {
                let suffix = normalized(String(result[result.index(after: opening)..<result.index(before: result.endIndex)]))
                if versionWords.contains(where: { suffix.contains($0) }) { break }
                result = String(result[..<opening]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return normalized(result)
        }
        struct Key: Hashable {
            let title: String
            let artist: String
        }
        var index = [Key: [Track]]()
        for track in tracks {
            index[Key(title: normalized(track.title), artist: normalized(track.artist)), default: []].append(track)
        }
        var seen = Set<String>()
        return hits.flatMap { hit -> [Track] in
            let exact = Key(title: normalized(hit.title), artist: normalized(hit.artist))
            if let tracks = index[exact] { return tracks }
            let translated = Key(title: withoutTranslation(hit.title), artist: withoutTranslation(hit.artist))
            return index[translated] ?? []
        }.filter { seen.insert($0.id).inserted }
    }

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
