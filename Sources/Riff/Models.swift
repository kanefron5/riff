import Foundation

struct Source: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var path: String
    var volumeID: String
    var relativePath: String
    var automatic: Bool
    var lastScan: Date?
    var online: Bool
}

struct AudioTags: Sendable {
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var genre: String
    var year: Int
    var disc: Int
    var number: Int
    var duration: Double
    var artwork: String?
}

struct Track: Identifiable, Hashable, Sendable {
    var id: String
    var sourceID: String
    var path: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var genre: String
    var year: Int
    var disc: Int
    var number: Int
    var duration: Double
    var artwork: String?
    var added: Date
    var liked: Date?
}

struct Playlist: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var trackIDs: [String]
}

struct Listen: Identifiable, Sendable {
    var id: String
    var trackID: String
    var started: Date
    var seconds: Double
    var repeated: Bool
    var manual = false
    var skipped = false
}

struct Snapshot: Sendable {
    var sources: [Source]
    var tracks: [Track]
    var playlists: [Playlist]
    var listens: [Listen]
}

enum AudioTools {
    static func url(_ name: String) -> URL? {
        let local = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
        return [local, URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
            .map { $0.appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
