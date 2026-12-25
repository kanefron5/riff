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

    package static func normalizedTitle(_ value: String) -> String {
        normalized(value).trimmingCharacters(in: CharacterSet(charactersIn: ".…?! "))
    }

    package func exists(in catalog: Catalog) -> Bool {
        let name = Self.normalized(artist)
        let album = Self.normalizedTitle(title)
        return catalog.tracks.contains {
            Self.normalizedTitle($0.album) == album &&
            Self.libraryArtists(for: $0).contains(name)
        } || (type == "Single" && catalog.tracks.contains {
            Self.normalizedTitle($0.title) == album && Self.libraryArtists(for: $0).contains(name)
        })
    }

    package static func libraryArtists(for track: Track) -> Set<String> {
        Set(([track.creditedArtist, track.artist] + track.artists).map(normalized).filter { !$0.isEmpty })
    }
}
