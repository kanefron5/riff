import Foundation

package struct NewRelease: Codable, Identifiable, Hashable, Sendable {
    package let id: String
    package let artist: String
    package let title: String
    package let date: String
    package let type: String
    package let localArtwork: URL?

    package init(id: String, artist: String, title: String, date: String, type: String, localArtwork: URL? = nil) {
        self.id = id
        self.artist = artist
        self.title = title
        self.date = date
        self.type = type
        self.localArtwork = localArtwork
    }

    package var kind: ReleaseKind? { ReleaseKind(rawValue: type) }

    package var artworkURL: URL? { localArtwork ?? URL(string: "https://coverartarchive.org/release-group/\(id)/front-250") }

    package var url: URL? { localArtwork == nil ? URL(string: "https://musicbrainz.org/release-group/\(id)") : nil }

    package static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    package func exists(in catalog: Catalog) -> Bool {
        let name = Self.normalized(artist)
        let album = Self.normalized(title)
        return catalog.tracks.contains {
            Self.normalized($0.album) == album &&
            (Self.normalized($0.creditedArtist) == name || Self.normalized($0.artist) == name)
        } || (type == "Single" && catalog.tracks.contains {
            Self.normalized($0.title) == album && Self.normalized($0.artist) == name
        })
    }
}
