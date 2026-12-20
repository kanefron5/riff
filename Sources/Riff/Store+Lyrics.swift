import Foundation

extension Store {
    func loadLyrics() async {
        lyrics = nil
        guard let track = player.current, let url = player.resolve(track) else {
            showingLyrics = false
            return
        }
        var text = await Metadata.lyrics(url).map { SongLyrics($0) }
        guard !Task.isCancelled, player.current?.id == track.id else { return }
        if text == nil {
            text = try? await library.downloadedLyrics(for: track)?.lyrics
        }
        guard !Task.isCancelled, player.current?.id == track.id else { return }
        lyrics = text
        if text == nil { showingLyrics = false }
    }

    func clearLyricsCache() async {
        do {
            try await library.clearLyricsCache()
            message("Кеш текстов очищен")
        } catch {
            alert = error.localizedDescription
        }
    }
}
