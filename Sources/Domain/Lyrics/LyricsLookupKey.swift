import Foundation

package struct LyricsLookupKey: Codable, Hashable, Sendable {
    package let artist: String
    package let title: String
    package let album: String
    package let duration: Double

    package init(artist: String, title: String, album: String, duration: Double) {
        self.artist = artist
        self.title = title
        self.album = album
        self.duration = duration.isFinite ? duration.rounded() : 0
    }

    package var storageKey: String {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(self), as: UTF8.self)
        }
    }
}

extension Track {
    package var lyricsLookupKey: LyricsLookupKey {
        LyricsLookupKey(artist: artist, title: title, album: album, duration: duration)
    }
}
