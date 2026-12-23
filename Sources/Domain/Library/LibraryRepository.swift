import Foundation

package struct ScanResult: Sendable {
    package let errors: Int
    package let changedIDs: Set<String>
    package let date: Date
    package let audioChanged: Bool

    package init(errors: Int, changedIDs: Set<String>, date: Date, audioChanged: Bool) {
        self.errors = errors
        self.changedIDs = changedIDs
        self.date = date
        self.audioChanged = audioChanged
    }
}

package protocol LibraryRepository: PlaylistRepository, LyricsRepository, AudioIndexRepository {
    nonisolated var directory: URL { get }
    nonisolated func resolve(_ source: Source) -> URL?
    nonisolated func storageUsage() async -> StorageUsage?
    func refreshSources() throws -> [Source]
    func add(_ url: URL, automatic: Bool) throws -> Source
    func setAutomatic(_ id: String, _ enabled: Bool) throws
    func removeSource(_ id: String) throws
    func scan(_ id: String, progress: @Sendable @escaping (Int) -> Void) async throws -> ScanResult
    func scanChanges(ids: Set<String>) throws -> (tracks: [Track], playlists: [String: Playlist])
    func playlist(id: String) throws -> Playlist?
    func snapshot(includingHistory: Bool) throws -> Snapshot
    @discardableResult func like(_ trackID: String, _ liked: Bool) throws -> Date?
    func setLikedDate(_ trackID: String, _ date: Date?) throws
    func deleteListens(_ ids: Set<String>) throws
    func record(_ listen: Listen) throws
}

package enum PlaylistEdit: Sendable {
    case append([String])
    case remove(String)
    case move(String, offset: Int)
}

package protocol PlaylistRepository: Actor {
    func createPlaylist(_ name: String) throws -> String
    func renamePlaylist(_ id: String, _ name: String) throws
    func deletePlaylist(_ id: String) throws
    @discardableResult func editPlaylist(_ playlistID: String, _ edit: PlaylistEdit) throws -> Int
}

package protocol LyricsRepository: Actor {
    func searchLyrics(_ query: String) throws -> [String]
    func onlineLyricSearch(_ query: String) async throws -> [LyricSearchHit]
    func cachedOrRemoteLyrics(for track: Track, allowRemote: Bool) async throws -> DownloadedLyrics?
    nonisolated func embeddedLyrics(at url: URL) async -> String?
    func clearLyricsCache() throws
}

package enum RadioSeedState: Sendable {
    case pending, ready, silent, unavailable
}

package protocol AudioIndexRepository: Actor {
    func recommendationVectors() async throws -> [String: [Float]]
    func releaseVectors()
    func profileVectors(ids: Set<String>) throws -> [String: [Float]]
    func radioSeedState(_ id: String) throws -> RadioSeedState
    func indexProgress() throws -> AudioProgress
    func resetAudio() throws
    func analysisPlan(loudness: Bool, recommendations: Bool) throws -> AudioAnalysisPlan
    nonisolated func makeRanker() -> any TrackRanking
}

package protocol TrackRanking: Actor {
    func ranked(_ mode: Mix, limit: Int, catalog: Catalog, sources: [Source],
              history: [Listen], recent: [Track], discover: Bool) async throws -> [Track]
}

package struct AudioAnalysisPlan: Sendable {
    package let gains: [String: Double]
    package let loudnessIDs: Set<String>
    package let recommendationIDs: Set<String>
    package let analyze: @Sendable (Track, Source, Int) async throws -> AudioAnalysisResult

    package init(gains: [String: Double], loudnessIDs: Set<String>, recommendationIDs: Set<String>,
                 analyze: @escaping @Sendable (Track, Source, Int) async throws -> AudioAnalysisResult) {
        self.gains = gains
        self.loudnessIDs = loudnessIDs
        self.recommendationIDs = recommendationIDs
        self.analyze = analyze
    }
}

package struct AudioAnalysisResult: Sendable {
    package var gain: Double?
    package var indexed = false
    package var offline = false
    package var error: String?
    package init() {}
}
