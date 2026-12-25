import XCTest
@testable import AppState
@testable import RiffvelioData
@testable import RiffvelioDomain
import RiffvelioUI
@testable import SettingsFeature

final class SettingsTests: XCTestCase {
    func testWeightEntrySearch() {
        let entry = WeightLog.Entry(title: "В пути", date: nil, reason: "Любимые", delta: 1, total: 1)
        XCTAssertTrue(entry.matches(""))
        XCTAssertTrue(entry.matches("ПУТИ"))
        XCTAssertTrue(entry.matches("любим"))
        XCTAssertFalse(entry.matches("плейлист"))
    }

    func testAnalysisTime() {
        let progress = AudioProgress(total: 4145, indexed: 958, failed: 7, offline: 180)
        XCTAssertEqual(progress.remaining, 3000)
        XCTAssertEqual(AudioProgress.estimate(tracks: progress.remaining, secondsPerTrack: 0.4), "около 20 мин")
        XCTAssertEqual(AudioProgress.estimate(tracks: 1), "меньше минуты")
        XCTAssertEqual(AudioProgress.estimate(tracks: 12000), "около 1 ч")
        XCTAssertEqual(AudioProgress.estimate(tracks: 4145), "около 21 мин")
    }

    func testAboutSection() {
        let model = SettingsViewModel()
        XCTAssertEqual(model.sections(sources: []).last, .about)
        XCTAssertNotNil(model.version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression))
        model.query = "версия Riffvelio"
        XCTAssertEqual(model.sections(sources: []), [.about])
    }

    func testSectionSearch() {
        let source = Source(id: "1", name: "Концерты", path: "/Volumes/USB", volumeID: "", relativePath: "",
                            automatic: false, lastScan: nil, online: false)
        func matches(_ text: String) -> [SettingsSection] {
            SettingsSection.allCases.filter { $0.matches(text, sources: [source]) }
        }
        XCTAssertEqual(matches("  "), SettingsSection.allCases)
        XCTAssertEqual(matches("оформление"), [.general])
        XCTAssertEqual(matches("язык"), [.general])
        XCTAssertEqual(matches("appearance"), [.general])
        XCTAssertTrue(matches("индикатор громкости").isEmpty)
        XCTAssertEqual(matches("developer"), [.about])
        XCTAssertEqual(matches("РАДИО"), [.recommendations])
        XCTAssertEqual(matches("музыка  очередь"), [.recommendations])
        XCTAssertEqual(matches("индекс"), [.recommendations])
        XCTAssertEqual(matches("место на диске"), [.storage])
        XCTAssertEqual(matches("Genius"), [.online])
        XCTAssertEqual(matches("LRCLIB"), [.online, .storage])
        XCTAssertEqual(matches("плавный переход"), [.playback])
        XCTAssertEqual(matches("выравнивание громкости"), [.playback])
        XCTAssertEqual(matches("концерты usb"), [.library])
        XCTAssertTrue(matches("несуществующий параметр").isEmpty)
    }

    func testReleaseArtworkStorageAndClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioReleaseArtwork-\(UUID().uuidString)")
        let artwork = StorageUsage.releaseArtworkDirectory(in: directory)
        try FileManager.default.createDirectory(at: artwork, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(count: 4096).write(to: artwork.appendingPathComponent("cover"))
        try Data(count: 1024).write(to: directory.appendingPathComponent("Library.sqlite"))
        let before = try StorageUsage.measure(in: directory)
        XCTAssertGreaterThan(before.releaseArtwork, 0)
        XCTAssertEqual(before.artwork, 0)
        try await RemoteArtwork.clearCache(in: directory)
        let after = try StorageUsage.measure(in: directory)
        XCTAssertEqual(after.releaseArtwork, 0)
        XCTAssertEqual(after.database, before.database)
        XCTAssertFalse(FileManager.default.fileExists(atPath: artwork.path))
    }

    func testStorageUsage() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioStorage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(repeating: 1, count: 1024).write(to: directory.appendingPathComponent("Library.sqlite"))
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Artwork"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 2048).write(to: directory.appendingPathComponent("Artwork/cover.jpg"))

        let usage = try StorageUsage.measure(in: directory)
        XCTAssertGreaterThan(usage.database, 0)
        XCTAssertGreaterThan(usage.artwork, 0)
        try Data(count: 4096).write(to: directory.appendingPathComponent("song.wav"))
        XCTAssertEqual(try StorageUsage.measure(in: directory).total, usage.total)
        try Data(count: 4096).write(to: directory.appendingPathComponent("Library.sqlite-wal"))
        XCTAssertGreaterThan(try StorageUsage.measure(in: directory).database, usage.database)
        try Data(count: 4096).write(to: directory.appendingPathComponent("Library.sqlite-shm"))
        try Data(count: 4096).write(to: directory.appendingPathComponent(".DS_Store"))
        XCTAssertEqual(try StorageUsage.measure(in: directory).artwork, usage.artwork)
    }
}

extension SettingsTests {
    func testLoudnessETA() {
        var eta = LoudnessETA(start: 0)
        eta.add(duration: 18300)
        XCTAssertNil(eta.estimate())
        eta.finish(duration: 100, measured: true, now: 3)
        XCTAssertEqual(eta.estimate(), "около 9 мин")
        // Two more concurrent completions at the same instant triple throughput.
        eta.finish(duration: 100, measured: true, now: 3)
        eta.finish(duration: 100, measured: true, now: 3)
        XCTAssertEqual(eta.estimate(), "около 3 мин")
        eta.finish(duration: 6000, measured: false)
        XCTAssertEqual(eta.estimate(), "около 2 мин")
        // Discard the slow startup once a full window of faster results is available.
        eta.finish(duration: 6000, measured: true, now: 33)
        XCTAssertEqual(eta.estimate(), "меньше минуты")
    }
}
