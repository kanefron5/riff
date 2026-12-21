import Foundation
import RiffDomain

extension Store {
    final class LibraryState {
        fileprivate var lastSave: Task<Void, Never>?
        fileprivate var libraryWrite: Task<Void, Never>?
        fileprivate var reloadID = 0
        fileprivate var loadedHistory = false
        fileprivate var deletedListens = Set<String>()
    }

    package func finishWrites() async {
        await writes.lastSave?.value
        await writes.libraryWrite?.value
    }

    package func artURL(_ key: String?) -> URL? {
        key.map { directory.appendingPathComponent("Artwork", isDirectory: true).appendingPathComponent($0) }
    }

    package func file(_ t: Track, verifyVolume: Bool = false) -> URL? {
        let latest = catalog.byID[t.id] ?? t
        guard let source = sources.first(where: { $0.id == latest.sourceID && $0.online }) else { return nil }
        // A mount notification may arrive just after the user presses Play.
        let root = verifyVolume ? library.resolve(source) : URL(fileURLWithPath: source.path, isDirectory: true)
        return root?.appendingPathComponent(latest.path)
    }
    package func offline(_ t: Track) -> Bool { !sources.contains { $0.id == t.sourceID && $0.online } }
    package func liked(_ t: Track) -> Bool { catalog.byID[t.id]?.liked != nil }

    package func deleteListens(_ ids: Set<String>) {
        let previous = writes.lastSave
        writes.lastSave = Task {
            await previous?.value
            do {
                try await library.deleteListens(ids)
                writes.deletedListens.formUnion(ids)
                listens.removeAll { ids.contains($0.id) }
                updateWeights()
            } catch { alert = error.localizedDescription }
        }
    }

    package func record(_ event: Listen) {
        guard !writes.deletedListens.contains(event.id) else { return }
        if let index = listens.firstIndex(where: { $0.id == event.id }) {
            listens[index] = event
        } else {
            listens.insert(event, at: 0)
        }
        updateWeights()
        let previous = writes.lastSave
        writes.lastSave = Task {
            await previous?.value
            // Deletion may have completed while this checkpoint was queued.
            guard !writes.deletedListens.contains(event.id) else { return }
            do { try await library.record(event) }
            catch { alert = error.localizedDescription }
        }
    }

    package func reload(index: Bool = true) async throws {
        writes.reloadID += 1
        let revision = writes.reloadID
        let state = try await library.snapshot()
        var next = await Task.detached(priority: .userInitiated) { Catalog(state.tracks, state.playlists) }.value
        guard revision == writes.reloadID else { return }
        next.albumArtistsOnly = albumArtistsOnly
        catalog = next
        let changed = sources != state.sources
        sources = state.sources
        if index || changed { refreshAudio(priorityID: player.current?.id) }
        if !writes.loadedHistory {
            let current = Set(listens.map(\.id))
            listens += state.listens.filter { !current.contains($0.id) }
            writes.loadedHistory = true
            player.restore(catalog: catalog.byID, history: listens, recommendations: recommendations)
        }
        if index || changed { refreshLoudness() }
        updateWeights()
        player.refreshAvailability()
    }

    private func updateWeights() {
        guard writes.loadedHistory else { return }
        refreshWeightLog()
    }

    // Serialize writes so two quick edits to the same playlist cannot race.
    func edit(_ body: @escaping @MainActor (any LibraryRepository) async throws -> Void) {
        let previous = writes.libraryWrite
        writes.libraryWrite = Task {
            await previous?.value
            do { try await body(library); try await reload(index: false) }
            catch { alert = error.localizedDescription }
        }
    }

    package func automatic(_ source: Source, enabled: Bool) {
        edit { db in try await db.setAutomatic(source.id, enabled) }
    }
    package func remove(_ source: Source) {
        edit { db in try await db.removeSource(source.id) }
    }
    package func favorite(_ t: Track) {
        edit { db in
            let add = !self.liked(t)
            try await db.like(t.id, add)
            self.message(add ? "Добавлено в любимые треки" : "Удалено из любимых треков")
        }
    }

    package func refreshWeightLog() {
        if weightLog.enabled { weightLog.update(catalog, listens) }
    }

    package func weightEntries(current: Bool, query: String) -> [WeightLog.Entry] {
        let entries = current ? WeightLog.contributions(catalog, listens) : weightLog.changes
        return entries.filter { $0.matches(query) }
    }
}
