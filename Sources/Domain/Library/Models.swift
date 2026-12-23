import Foundation

package struct Source: Identifiable, Hashable, Sendable {
    package init(id: String,
                 name: String,
                 path: String,
                 volumeID: String,
                 relativePath: String,
                 automatic: Bool,
                 lastScan: Date?,
                 online: Bool) {
        self.id = id
        self.name = name
        self.path = path
        self.volumeID = volumeID
        self.relativePath = relativePath
        self.automatic = automatic
        self.lastScan = lastScan
        self.online = online
    }

    package var id: String
    package var name: String
    package var path: String
    package var volumeID: String
    package var relativePath: String
    package var automatic: Bool
    package var lastScan: Date?
    package var online: Bool
}

package struct AudioTags: Sendable {
    package init(title: String,
                 artist: String,
                 album: String,
                 albumArtist: String,
                 genre: String,
                 year: Int,
                 disc: Int,
                 number: Int,
                 duration: Double,
                 artwork: String?) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.disc = disc
        self.number = number
        self.duration = duration
        self.artwork = artwork
    }

    package var title: String
    package var artist: String
    package var album: String
    package var albumArtist: String
    package var genre: String
    package var year: Int
    package var disc: Int
    package var number: Int
    package var duration: Double
    package var artwork: String?
    package var lyrics: String? = nil
}

package struct Track: Identifiable, Hashable, Sendable {
    package init(id: String,
                 sourceID: String,
                 path: String,
                 title: String,
                 artist: String,
                 album: String,
                 albumArtist: String,
                 genre: String,
                 year: Int,
                 disc: Int,
                 number: Int,
                 duration: Double,
                 artwork: String?,
                 added: Date,
                 liked: Date?) {
        self.id = id
        self.sourceID = sourceID
        self.path = path
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.disc = disc
        self.number = number
        self.duration = duration
        self.artwork = artwork
        self.added = added
        self.liked = liked
    }

    package var id: String
    package var sourceID: String
    package var path: String
    package var title: String
    package var artist: String
    package var album: String
    package var albumArtist: String
    package var genre: String
    package var year: Int
    package var disc: Int
    package var number: Int
    package var duration: Double
    package var artwork: String?
    package var added: Date
    package var liked: Date?
}

package struct Playlist: Identifiable, Hashable, Sendable {
    package init(id: String, name: String, trackIDs: [String]) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
    }

    package var id: String
    package var name: String
    package var trackIDs: [String]
}

package struct Listen: Identifiable, Sendable {
    package init(id: String,
                 trackID: String,
                 started: Date,
                 seconds: Double,
                 repeated: Bool,
                 manual: Bool = false,
                 skipped: Bool = false) {
        self.id = id
        self.trackID = trackID
        self.started = started
        self.seconds = seconds
        self.repeated = repeated
        self.manual = manual
        self.skipped = skipped
    }

    package var id: String
    package var trackID: String
    package var started: Date
    package var seconds: Double
    package var repeated: Bool
    package var manual: Bool = false
    package var skipped: Bool = false
}

package struct Snapshot: Sendable {
    package init(sources: [Source], tracks: [Track], playlists: [Playlist], listens: [Listen]) {
        self.sources = sources
        self.tracks = tracks
        self.playlists = playlists
        self.listens = listens
    }

    package var sources: [Source]
    package var tracks: [Track]
    package var playlists: [Playlist]
    package var listens: [Listen]
}
