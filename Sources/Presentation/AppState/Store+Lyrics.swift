import Foundation
import RiffDomain

extension Store {
    package func loadLyrics() async {
        lyrics = nil
        guard let track = player.current, let url = player.resolve(track) else {
            showingLyrics = false
            return
        }
        var text = await library.embeddedLyrics(at: url).map { SongLyrics($0) }
        guard !Task.isCancelled, player.current?.id == track.id else { return }
        if text == nil {
            text = try? await library.cachedOrRemoteLyrics(for: track)?.lyrics
        }
        guard !Task.isCancelled, player.current?.id == track.id else { return }
        lyrics = text
        if text == nil { showingLyrics = false }
    }

    package func clearLyricsCache() async {
        do {
            try await library.clearLyricsCache()
            message("Кеш текстов очищен")
        } catch {
            alert = error.localizedDescription
        }
    }
}
