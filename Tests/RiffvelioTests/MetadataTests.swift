import Foundation
import ImageIO
import XCTest
@testable import AudioSupport
@testable import RiffvelioData
@testable import RiffvelioDomain

final class MetadataTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioTags-\(UUID().uuidString)")
    private var cache: URL { root.appendingPathComponent("artwork") }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func ffmpeg(_ arguments: [String]) throws {
        guard let executable = AudioTools.url("ffmpeg") else { throw XCTSkip("FFmpeg нужен для создания тестовых файлов") }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["-nostdin", "-v", "error", "-y"] + arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    func testEmbeddedLyrics() async throws {
        for ext in ["mp3", "m4a", "flac", "ogg", "wav"] {
            let url = root.appendingPathComponent("song.\(ext)")
            var args = ["-f", "lavfi", "-i", "anullsrc", "-t", "0.1"]
            if ext != "wav" { args += ["-metadata", "lyrics=Строка 1\nСтрока 2"] }
            if ext == "ogg" { args += ["-c:a", "libopus"] }
            try ffmpeg(args + [url.path])
            let lyrics = await Metadata.lyrics(url)
            XCTAssertEqual(lyrics, ext == "wav" ? nil : "Строка 1\nСтрока 2", ext)
        }
    }

    private func makeCover(_ name: String, color: String = "red") throws -> URL {
        let url = root.appendingPathComponent(name)
        try ffmpeg(["-f", "lavfi", "-i", "color=\(color):s=1024x1024", "-frames:v", "1", "-update", "1", url.path])
        return url
    }

    private func makeTrack(
        _ file: String, _ codec: [String], artwork: URL? = nil, includeTags: Bool = true
    ) throws -> URL {
        let url = root.appendingPathComponent(file)
        var args = ["-f", "lavfi", "-i", "sine=duration=1"]
        if let artwork {
            args += ["-i", artwork.path, "-map", "0:a", "-map", "1:v", "-c:v", "copy", "-disposition:v", "attached_pic"]
        }
        args += codec
        if includeTags {
            for pair in ["title=Крылья", "artist=Группа", "album=Дебют", "album_artist=Коллектив",
                         "date=1999-02-14", "disc=2/4", "track=7/9", "genre=Рок"] {
                args += ["-metadata", pair]
            }
        }
        try ffmpeg(args + [url.path])
        return url
    }

    private func checkTags(_ tags: AudioTags, ext: String) {
        XCTAssertEqual(tags.artist, "Группа", ext)
        XCTAssertEqual(tags.title, "Крылья", ext)
        XCTAssertEqual(tags.album, "Дебют", ext)
        XCTAssertEqual(tags.genre, "Рок", ext)
        XCTAssertEqual(tags.year, 1999, ext)
        XCTAssertEqual(tags.duration, 1, accuracy: 0.1, ext)
        XCTAssertEqual(tags.number, 7, ext)
        if ext != "wav" {
            XCTAssertEqual(tags.albumArtist, "Коллектив", ext)
            XCTAssertEqual(tags.disc, 2, ext)
        }
    }

    func testEmbeddedCoversAndRussianTags() async throws {
        let cover = try makeCover("original.jpg")
        _ = try makeCover("Folder.jpg", color: "blue")
        let expected = try XCTUnwrap(Metadata.cacheArtwork(Data(contentsOf: cover), in: cache))
        for (file, codec) in [("диск.flac", "flac"), ("сингл.mp3", "libmp3lame"),
                              ("дорожка.m4a", "aac"), ("без потерь.m4a", "alac")] {
            let url = try makeTrack(file, ["-c:a", codec], artwork: cover)
            let tags = try await Metadata.read(url, cache: cache)
            checkTags(tags, ext: file)
            XCTAssertEqual(tags.artwork, expected, file)
        }
        let paths = try FileManager.default.contentsOfDirectory(atPath: cache.path)
        XCTAssertEqual(paths, [expected])
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(cache.appendingPathComponent(expected) as CFURL, nil))
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(image, 0, nil)?.width, 800)
    }

    func testStreamAndContainerTagsWithSidecar() async throws {
        let folder = try makeCover("CoVeR.JPG")
        let expected = try XCTUnwrap(Metadata.cacheArtwork(Data(contentsOf: folder), in: cache))
        for (ext, codec) in [("ogg", ["-c:a", "vorbis", "-strict", "experimental", "-ac", "2"]),
                             ("opus", ["-c:a", "libopus"]), ("wav", ["-c:a", "pcm_s16le"])] {
            let url = try makeTrack("трек.\(ext)", codec)
            let tags = try await Metadata.read(url, cache: cache)
            checkTags(tags, ext: ext)
            XCTAssertEqual(tags.artwork, expected, ext)
        }
        let trackImage = try makeCover("трек.png", color: "green")
        let result = try await Metadata.read(root.appendingPathComponent("трек.wav"), cache: cache)
        XCTAssertNotEqual(result.artwork, expected)
        XCTAssertEqual(result.artwork, Metadata.cacheArtwork(try Data(contentsOf: trackImage), in: cache))
    }

    func testMissingTagsAndInvalidArt() async throws {
        let name = "Группа/2001 - Дебют/05 - Море.flac"
        let folder = root.appendingPathComponent(name).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([0, 1, 2, 3]).write(to: folder.appendingPathComponent("folder.jpg"))
        let url = try makeTrack(name, ["-c:a", "flac"], includeTags: false)
        let tags = try await Metadata.read(url, cache: cache)
        XCTAssertEqual(tags.title, "Море")
        XCTAssertEqual(tags.artist, "Группа")
        XCTAssertEqual(tags.album, "Дебют")
        XCTAssertEqual(tags.number, 5)
        XCTAssertEqual(tags.year, 2001)
        XCTAssertNil(tags.artwork)
    }

    func testInvalidAudioAndRemoteURLsAreRejected() async throws {
        let corrupt = root.appendingPathComponent("bad.mp3")
        try Data("not music".utf8).write(to: corrupt)
        for url in [corrupt, URL(string: "https://example.invalid/test.flac")!] {
            do {
                _ = try await Metadata.read(url, cache: cache)
                XCTFail("Accepted invalid input")
            } catch {}
        }
    }
}
