import RiffvelioDiagnostics
import RiffvelioLocalization
import Foundation
import RiffvelioDomain

extension Store {
    final class LibraryState {
        fileprivate var lastSave: Task<Void, Never>?
        fileprivate var libraryWrite: Task<Void, Error>?
        fileprivate var loadedHistory = false
        fileprivate var deletedListens = Set<String>()
    }

    package func finishWrites() async {
        await writes.lastSave?.value
        _ = await writes.libraryWrite?.result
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
                Diagnostics.shared.log(.info, .historyChanged)
            } catch { Diagnostics.shared.log(.warning, .libraryEditFailed, failure: .classify(error)); alert = error.localizedDescription }
        }
    }

    package func record(_ event: Listen) {
        guard !writes.deletedListens.contains(event.id) else { return }
        if let index = listens.firstIndex(where: { $0.id == event.id }) {
            let progress = ListeningProgress(previous: historyRevision, old: listens[index], event: event,
                                             newer: index > 0 ? listens[index - 1].started : nil)
            listens[index] = event
            listeningProgress = progress
        } else {
            listens.insert(event, at: 0)
        }
        updateWeights()
        let previous = writes.lastSave
        writes.lastSave = Task {
            await previous?.value
            // Deletion may have completed while this checkpoint was queued.
            guard !writes.deletedListens.contains(event.id) else { return }
            let trace = Diagnostics.shared.begin(.history)
            do { try await trace.run(.write) { try await library.record(event) } }
            catch { Diagnostics.shared.log(.warning, .historyChanged, failure: .classify(error)); alert = error.localizedDescription }
        }
    }

    package func reload(index: Bool = true) async throws {
        try await serialized { try await self.loadCatalog(index: index) }.value
    }

    private func loadCatalog(index: Bool) async throws {
        let state = try await library.snapshot(includingHistory: !writes.loadedHistory)
        var next = await Task.detached(priority: .userInitiated) { Catalog(state.tracks, state.playlists) }.value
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
        updateWeights()
        player.refreshMetadata(from: next.byID)
        player.refreshAvailability()
        syncPlayerLyrics(player.current)
    }

    private func updateWeights() {
        guard writes.loadedHistory else { return }
        refreshWeightLog()
    }

    // Scanning files stays concurrent. Publish committed changes in the same
    // sequence as edits so a background catalog build cannot undo a later like.
    @discardableResult
    private func serialized(_ body: @escaping @MainActor () async throws -> Void) -> Task<Void, Error> {
        let previous = writes.libraryWrite
        let task = Task {
            _ = await previous?.result
            try await body()
        }
        writes.libraryWrite = task
        return task
    }

    func applyScan(_ result: ScanResult, sourceID: String) async throws {
        try await serialized { [self] in
            guard let index = sources.firstIndex(where: { $0.id == sourceID }) else { return }
            sources[index].lastScan = result.date
            guard !result.changedIDs.isEmpty else { return }
            let changes: (tracks: [Track], playlists: [String: Playlist])
            do {
                changes = try await library.scanChanges(ids: result.changedIDs)
            } catch {
                // SQLite already committed the scan. The next scan may have no changes.
                try await loadCatalog(index: true)
                return
            }
            let previous = catalog
            var next = await Task.detached(priority: .userInitiated) {
                let retained = previous.tracks.filter { !result.changedIDs.contains($0.id) }
                let lists = previous.playlists.map { changes.playlists[$0.id] ?? $0 }
                return Catalog(retained + changes.tracks, lists)
            }.value
            next.albumArtistsOnly = albumArtistsOnly
            catalog = next
            player.refreshMetadata(from: next.byID)
            if result.audioChanged { refreshAudio(priorityID: player.current?.id) }
            updateWeights()
            player.refreshAvailability()
        syncPlayerLyrics(player.current)
        }.value
    }

    func edit(_ body: @escaping @MainActor (any LibraryRepository) async throws -> Void) {
        serialized { [self] in
            let trace = Diagnostics.shared.begin(.library)
            do { try await trace.run(.write) { try await body(library) } }
            catch {
                Diagnostics.shared.log(.warning, .libraryEditFailed, failure: .classify(error))
                alert = error.localizedDescription
            }
        }
    }

    func editPlaylist(_ id: String, _ body: @escaping @MainActor (any LibraryRepository) async throws -> Void) {
        edit { db in
            let trace = Diagnostics.shared.begin(.playlist)
            try await trace.run(.write) { try await body(db) }
            Diagnostics.shared.log(.info, .playlistChanged)
            try await trace.run(.read) { try await self.refreshPlaylist(id) }
        }
    }

    func refreshPlaylist(_ id: String) async throws {
        let list = try await library.playlist(id: id)
        catalog.updatePlaylist(id, with: list)
        updateWeights()
    }

    package func automatic(_ source: Source, enabled: Bool) {
        edit { db in
            try await db.setAutomatic(source.id, enabled)
            if let index = self.sources.firstIndex(where: { $0.id == source.id }) {
                self.sources[index].automatic = enabled
            }
        }
    }
    package func remove(_ source: Source) {
        guard !isDemo else { return }
        edit { db in
            try await db.removeSource(source.id)
            try await self.loadCatalog(index: true)
        }
    }
    package func favorite(_ t: Track) {
        edit { db in
            let add = !self.liked(t)
            let liked = try await db.like(t.id, add)
            Diagnostics.shared.log(.info, .favoritesChanged, metrics: [.enabled: liked == nil ? 0 : 1])
            self.catalog.updateLike(t.id, liked: liked)
            self.updateWeights()
            self.message(add ? L("added.to.favorite.tracks") : L("removed.from.favorite.tracks"))
        }
    }

    package func removeFavoriteWithUndo(_ track: Track) {
        edit { db in
            guard let previousDate = self.catalog.byID[track.id]?.liked else { return }
            _ = try await db.like(track.id, false)
            self.catalog.updateLike(track.id, liked: nil)
            self.updateWeights()
            self.message(L("removed.from.favorite.tracks"), undo: { [weak store = self] in
                guard let store else { return }
                store.edit { [store] db in
                    try await db.setLikedDate(track.id, previousDate)
                    store.catalog.updateLike(track.id, liked: previousDate)
                    store.updateWeights()
                    store.message(L("added.to.favorite.tracks"))
                }
            })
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
