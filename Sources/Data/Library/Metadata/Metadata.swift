import RiffvelioLocalization
import AVFoundation
import Foundation
import RiffvelioDomain

enum Metadata {
    static let extensions: Set<String> = [
        "mp3", "mp2", "flac", "m4a", "m4b", "m4r", "alac", "aac", "mp4", "ogg", "oga", "opus",
        "wav", "wave", "aif", "aiff", "aifc", "caf", "au", "snd", "wma", "ape", "wv", "mpc", "tta",
        "ac3", "eac3", "dts", "amr", "3ga", "mka", "tak", "dsf", "dff", "spx", "weba"
    ]

    // Core Audio doesn't consistently decode the character set of RIFF and AIFF tags.
    private static let native: Set<String> = ["mp3", "flac", "m4a", "m4b", "m4r", "alac", "aac", "mp4", "caf"]

    enum Failure: Error { case unreadable, noAudio, invalidDuration, unavailableTool }

    static func read(_ url: URL, cache: URL) async throws -> AudioTags {
        guard url.isFileURL else { throw Failure.unreadable }
        let siblings = try FileManager.default.contentsOfDirectory(
            at: url.deletingLastPathComponent(), includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        var images: [String: URL] = [:]
        for file in siblings where imageExtensions.contains(file.pathExtension.lowercased()) {
            let attributes = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if attributes?.isRegularFile == true, attributes?.isSymbolicLink == false {
                images[file.lastPathComponent.lowercased()] = file
            }
        }
        return try await read(url, cache: cache, sidecar: sidecar(for: url, images: images))
    }

    /// The scanner has already enumerated the directory, so reuse its sidecar index.
    static func read(_ url: URL, cache: URL, sidecar: URL?) async throws -> AudioTags {
        guard url.isFileURL, cache.isFileURL, extensions.contains(url.pathExtension.lowercased()) else {
            throw Failure.unreadable
        }
        try Task.checkCancellation()
        let result: AudioTags
        if native.contains(url.pathExtension.lowercased()) {
            do {
                result = try await readNative(url, cache: cache)
            } catch {
                try Task.checkCancellation()
                result = try await probe(url, cache: cache)
            }
        } else {
            do {
                result = try await probe(url, cache: cache)
            } catch {
                try Task.checkCancellation()
                result = try await readNative(url, cache: cache)
            }
        }
        try Task.checkCancellation()
        var tags = result
        if tags.artwork == nil, let sidecar, sidecar.isFileURL {
            tags.artwork = cacheSidecar(sidecar, in: cache)
        }
        return tags
    }

    private static func readNative(_ url: URL, cache: URL) async throws -> AudioTags {
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw Failure.noAudio }
        if url.pathExtension.lowercased() == "mp4", try await !asset.loadTracks(withMediaType: .video).isEmpty {
            throw Failure.noAudio
        }
        let duration = try await asset.load(.duration).seconds
        var fields: [String: String] = [:]
        var artwork: String?
        for item in try await asset.load(.metadata) {
            let id = item.identifier?.rawValue ?? ""
            let field: String
            switch id {
            case "id3/USLT", "itsk/%A9lyr", "vorb/LYRICS", "vorb/UNSYNCEDLYRICS":
                field = "lyrics"
            case "id3/TPE2", "itsk/aART", "vorb/ALBUMARTIST", "vorb/ALBUM%20ARTIST", "vorb/ALBUM_ARTIST":
                field = "album_artist"
            case "id3/TCON", "itsk/%A9gen", "itsk/gnre", "vorb/GENRE", "caaf/info-genre":
                field = "genre"
            case "id3/TYER", "id3/TDRC", "itsk/%A9day", "vorb/DATE", "vorb/YEAR", "caaf/info-year":
                field = "date"
            case "id3/TRCK", "vorb/TRACKNUMBER", "vorb/TRACK", "caaf/info-track%20number":
                field = "track"
            case "id3/TPOS", "vorb/DISCNUMBER", "vorb/DISC":
                field = "disc"
            case "itsk/trkn", "itsk/disk":
                // iTunes stores two reserved bytes, then a big-endian UInt16.
                if let data = try? await item.load(.dataValue), data.count >= 4 {
                    fields[id == "itsk/trkn" ? "track" : "disc"] = String(Int(data[2]) * 256 + Int(data[3]))
                }
                continue
            default:
                switch item.commonKey {
                case .commonKeyTitle: field = "title"
                case .commonKeyArtist: field = "artist"
                case .commonKeyAlbumName: field = "album"
                case .commonKeyCreationDate: field = "date"
                case .commonKeyArtwork:
                    if artwork == nil, let data = try? await item.load(.dataValue) {
                        artwork = cacheArtwork(data, in: cache)
                    }
                    continue
                default: continue
                }
            }
            if let value = try? await item.load(.stringValue), !value.isEmpty {
                if field == "artist", let existing = fields[field], existing != value {
                    fields[field] = existing + ", " + value
                } else if fields[field] == nil {
                    fields[field] = value
                }
            }
        }
        if artwork == nil, url.pathExtension.lowercased() == "flac", let data = try? flacPicture(url) {
            artwork = cacheArtwork(data, in: cache)
        }
        return try makeTags(url: url, fields: fields, duration: duration, artwork: artwork)
    }

    static func makeTags(url: URL, fields: [String: String], duration: Double, artwork: String?) throws -> AudioTags {
        guard duration.isFinite, duration > 0 else { throw Failure.invalidDuration }
        func value(_ key: String) -> String? {
            guard let text = fields[key]?.replacingOccurrences(of: "\u{0}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        func number(_ string: String?) -> Int { Int((string ?? "").prefix(while: \.isNumber)) ?? 0 }

        var title = value("title") ?? url.deletingPathExtension().lastPathComponent
        var artist = value("artist") ?? value("album_artist")
        var album = value("album")
        var year = number(value("date") ?? value("year"))
        var track = number(value("track") ?? value("tracknumber"))
        // Only infer folder metadata from unambiguous Artist/1999 - Album/01 - Title layouts.
        if album == nil, artist == nil {
            let folder = url.deletingLastPathComponent()
            let parts = folder.lastPathComponent.components(separatedBy: " - ")
            let file = title.components(separatedBy: " - ")
            let parent = folder.deletingLastPathComponent().lastPathComponent
            if parts.count > 1, parts[0].count == 4, let y = Int(parts[0]), y > 0, !parent.isEmpty,
               file.count > 1, let n = Int(file[0]), (1...999).contains(n) {
                artist = parent
                album = parts.dropFirst().joined(separator: " - ")
                if year == 0 { year = y }
                if track == 0 { track = n }
                if value("title") == nil { title = file.dropFirst().joined(separator: " - ") }
            }
        }
        var tags = AudioTags(
            title: title, artist: artist ?? MetadataPlaceholder.artist, album: album ?? MetadataPlaceholder.album,
            albumArtist: value("album_artist") ?? "", genre: value("genre") ?? "", year: year,
            disc: number(value("disc") ?? value("discnumber")), number: track, duration: duration, artwork: artwork
        )
        tags.lyrics = value("lyrics") ?? value("unsyncedlyrics") ?? value("unsynchronisedlyrics") ?? value("uslt") ?? value("©lyr")
            ?? fields.keys.sorted().first(where: { $0.hasPrefix("lyrics-") }).flatMap(value)
        return tags
    }
}
