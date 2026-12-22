import Foundation
import RiffDomain

extension Library {
    package nonisolated func resolve(_ source: Source) -> URL? {
        LibraryVolumes.resolve(source)
    }

    package nonisolated func storageUsage() async -> StorageUsage? {
        await StorageUsage.load(in: directory)
    }

    package nonisolated func embeddedLyrics(at url: URL) async -> String? {
        await Metadata.lyrics(url)
    }

    package func cachedOrRemoteLyrics(for track: Track) async throws -> DownloadedLyrics? {
        try await downloadedLyrics(for: track)
    }

    package func indexProgress() throws -> AudioProgress {
        let items = try indexItems()
        return AudioProgress(total: items.count, indexed: items.filter(\.ready).count)
    }

    package nonisolated func makeRanker() -> any TrackRanking { Ranker(library: self) }
}
