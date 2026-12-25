import RiffvelioDiagnostics
import RiffvelioLocalization
import Foundation
import RiffvelioDomain

extension Store {
    func syncPlayerLyrics(_ track: Track?) {
        let available = track.flatMap { player.resolve($0) } != nil
        let changed = currentFileAvailable != available
        currentFileAvailable = available
        if !changed && lyricsTask != nil && lyricsTrackID == track?.id && lyricsLookupKey == track?.lyricsLookupKey { return }
        lyricsTask?.cancel()
        lyricsTrackID = track?.id
        lyricsLookupKey = track?.lyricsLookupKey
        lyrics = nil
        guard available else { showingLyrics = false; lyricsTask = nil; return }
        lyricsTask = Task { [weak self] in await self?.loadLyrics() }
    }

    package func loadLyrics() async {
        lyrics = nil
        guard let track = player.current, let url = player.resolve(track) else {
            showingLyrics = false
            return
        }
        var text = await library.embeddedLyrics(at: url).map { SongLyrics($0) }
        guard !Task.isCancelled, player.current?.id == track.id, player.current?.lyricsLookupKey == track.lyricsLookupKey else { return }
        if text == nil {
            text = try? await library.cachedOrRemoteLyrics(for: track, allowRemote: onlineLyricsEnabled && !isDemo)?.lyrics
        }
        guard !Task.isCancelled, player.current?.id == track.id, player.current?.lyricsLookupKey == track.lyricsLookupKey else { return }
        lyrics = text
        Diagnostics.shared.log(.debug, .lyricsLoaded, metrics: [.success: text == nil ? 0 : 1])
        if text == nil { showingLyrics = false }
    }

    package func clearLyricsCache() async {
        do {
            try await library.clearLyricsCache()
            message(L("lyrics.cache.cleared"))
        } catch {
            alert = error.localizedDescription
        }
    }
}
