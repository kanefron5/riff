import Foundation

package struct DownloadedLyrics: Sendable {
    package init(text: String, source: String, url: String?) {
        self.text = text
        self.source = source
        self.url = url
    }

    package let text: String
    package let source: String
    package let url: String?

    package var lyrics: SongLyrics { SongLyrics(text, source: source, url: url) }
}
