import AppState
import Observation
import RiffDomain

@MainActor @Observable final class StorageViewModel {
    private(set) var usage: StorageUsage?
    private(set) var loading = true
    private(set) var clearing = false
    private(set) var revision = 0

    func refresh() { revision += 1 }

    func load(from store: Store) async {
        loading = true
        let result = await store.storageUsage()
        guard !Task.isCancelled else { return }
        usage = result
        loading = false
    }

    func clearLyrics(in store: Store) {
        guard !clearing else { return }
        clearing = true
        Task {
            await store.clearLyricsCache()
            refresh()
            clearing = false
        }
    }
}
