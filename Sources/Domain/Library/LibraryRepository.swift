import Foundation

package protocol LibraryRepository: PlaylistRepository, LyricsRepository, AudioIndexRepository {
    nonisolated var directory: URL { get }
    nonisolated func resolve(_ source: Source) -> URL?
    nonisolated func storageUsage() async -> StorageUsage?
    func refreshSources() throws -> [Source]
    func add(_ url: URL, automatic: Bool) throws -> Source
    func setAutomatic(_ id: String, _ enabled: Bool) throws
    func removeSource(_ id: String) throws
    func scan(_ id: String, progress: @Sendable @escaping (Int) -> Void) async throws -> Int
    func loudnessEntries() throws -> [LoudnessEntry]
    func measureLoudness(_ entry: LoudnessEntry, at url: URL) async throws -> Double?
    func snapshot() throws -> Snapshot
    func like(_ trackID: String, _ liked: Bool) throws
    func deleteListens(_ ids: Set<String>) throws
    func record(_ listen: Listen) throws
}

package protocol PlaylistRepository: Actor {
    func createPlaylist(_ name: String) throws -> String
    func renamePlaylist(_ id: String, _ name: String) throws
    func deletePlaylist(_ id: String) throws
    func setTracks(_ playlistID: String, _ trackIDs: [String]) throws
}

package protocol LyricsRepository: Actor {
    func cachedOrRemoteLyrics(for track: Track) async throws -> DownloadedLyrics?
    nonisolated func embeddedLyrics(at url: URL) async -> String?
    func clearLyricsCache() throws
}

package protocol AudioIndexRepository: Actor {
    nonisolated func albumVectors() async throws -> [String: [Float]]
    func profileVectors(ids: Set<String>) throws -> [String: [Float]]
    func indexProgress() throws -> AudioProgress
    func resetAudio() throws
    nonisolated func index(catalog: Catalog, sources: [Source], priorityID: String?,
                           update: @MainActor (AudioProgress) -> Void) async
    nonisolated func makeRanker() -> any TrackRanking
}

package protocol TrackRanking: Actor {
    func ranked(_ mode: Mix, limit: Int, directory: URL, revision: Int, catalog: Catalog, sources: [Source],
              history: [Listen], recent: [Track], discover: Bool) throws -> [Track]
}

package struct LoudnessEntry: Sendable {
    package let id: String
    package let stamp: String
    package let gain: Double?

    package init(id: String, stamp: String, gain: Double?) {
        self.id = id
        self.stamp = stamp
        self.gain = gain
    }
}
