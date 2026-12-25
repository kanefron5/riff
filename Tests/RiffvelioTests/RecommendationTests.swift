import AVFAudio
import Accelerate
import XCTest
@testable import AppState
@testable import RiffvelioData
@testable import RiffvelioDomain

final class RecommendationTests: XCTestCase {
    private func song(_ id: String) -> Track {
        Track(id: id, sourceID: "local", path: id, title: id, artist: id, album: "",
              albumArtist: "", genre: "", year: 0, disc: 0, number: 0,
              duration: 180, artwork: nil, added: .distantPast, liked: nil)
    }

    private let vectors: [String:[Float]] = ["a":[1,0], "b":[0.8,0.6], "c":[0,1], "d":[1,0]]

    func testWeightChanges() {
        let log = WeightLog()
        let now = Date()
        var track = song("a")
        let catalog = Catalog([track])
        log.update(catalog, [], now: now)
        var event = Listen(id: "1", trackID: "a", started: now, seconds: 5, repeated: false)
        log.update(catalog, [event], now: now)
        XCTAssertEqual(log.changes.first?.delta, -2)
        event.seconds = 90
        log.update(catalog, [event], now: now)
        XCTAssertEqual(log.changes.first?.delta, 2.75)
        XCTAssertEqual(log.changes.first?.total, 0.75)
        log.update(catalog, [event], now: now.addingTimeInterval(86400))
        XCTAssertEqual(log.changes.count, 2)
        log.update(catalog, [], now: now)
        XCTAssertEqual(log.changes.first?.delta, -0.75)
        track.liked = now
        let liked = Catalog([track], [Playlist(id: "p", name: "Mix", trackIDs: ["a"])])
        log.update(liked, [], now: now)
        XCTAssertEqual(log.changes.first?.total, 5)
        XCTAssertEqual(WeightLog.contributions(liked, []).map(\.delta), [4, 1])
        log.update(catalog, [], now: now)
        XCTAssertEqual(log.changes.prefix(2).map(\.delta).sorted(), [-4, -1])
    }

    func testRadioOfflineAndCooldown() {
        var tracks = ["a","b","c","d"].map(song)
        tracks[3].sourceID = "usb"
        let catalog = Catalog(tracks)
        func rank(_ recent: [Track]) -> [String] {
            Taste.rank(.radio("a"), catalog: catalog, vectors: vectors, online: ["local"],
                       history: [], recent: recent, jitter: { 0 }).map(\.id)
        }
        XCTAssertEqual(rank([song("a")]), ["b","c"])
        XCTAssertEqual(rank([song("b"),song("a")]), ["c","b"])
        XCTAssertEqual(rank([song("a"),song("b"),song("c")]).first, "a")
    }

    func testRadioSpreadsArtistsAcrossTheQueue() {
        var seed = song("seed")
        seed.artist = "Seed"
        var tracks = [seed]
        var audio: [String: [Float]] = [seed.id: [1, 0]]
        for i in 0..<30 {
            var track = song("dominant-\(i)")
            track.artist = i.isMultiple(of: 2) ? "Sum 41" : " sum 41 "
            tracks.append(track)
            audio[track.id] = [1, 0]
        }
        for name in ["Other", "Third", "Fourth"] {
            for i in 0..<8 {
                var track = song("\(name)-\(i)")
                track.artist = name
                tracks.append(track)
                audio[track.id] = [0.98, 0.199]
            }
        }
        let ranked = Taste.rank(.radio(seed.id), catalog: Catalog(tracks), vectors: audio,
                                online: ["local"], history: [], recent: [seed], jitter: { 0 })
        let queue = Array(ranked.prefix(24))
        let artists = queue.map { $0.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        XCTAssertEqual(Set(artists).count, 4)
        XCTAssertEqual(Set(queue.map(\.id)).count, 24)
        XCTAssertFalse(queue.contains { $0.id == seed.id })
        for i in 2..<artists.count {
            XCTAssertFalse(artists[i] == artists[i - 1] && artists[i] == artists[i - 2])
        }
    }

    func testRadioKeepsAvailableTracksWhenOnlyOneArtistExists() {
        var tracks = ["a", "b", "c", "d"].map(song)
        for i in tracks.indices { tracks[i].artist = "One" }
        let result = Taste.rank(.radio("a"), catalog: Catalog(tracks), vectors: vectors,
                                online: ["local"], history: [], recent: [tracks[0]], jitter: { 0 })
        XCTAssertEqual(Set(result.map(\.id)), ["b", "c", "d"])
    }

    func testClustersAndColdStart() throws {
        let clusters = Taste.clusters([([1,0],3),([0,1],2),([0.8,0.6],1)])
        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].weight, 4)
        XCTAssertNil(Taste.unit([0,0]))
        let catalog = Catalog(["a","b","c"].map(song))
        let cold = Taste.rank(.wave, catalog: catalog, vectors: vectors, online: ["local"], history: [], recent: [])
        XCTAssertEqual(Set(cold.map(\.id)), ["a","b","c"])
        let next = Taste.rank(.continuation, catalog: catalog, vectors: vectors, online: ["local"],
                              history: [], recent: [song("a")], jitter: { 0 })
        XCTAssertEqual(next.first?.id, "b")
    }

    func testDiscoveryRespectsCooldownSkipsAndRadio() {
        var tracks = ["a","b","c","d","skip","recent"].map(song)
        tracks[0].liked = .now
        var audio = vectors
        audio["skip"] = [0,-1]
        audio["recent"] = [0,-1]
        let skip = Listen(id: "1", trackID: "skip", started: .now, seconds: 5, repeated: false, skipped: true)
        func first(_ mode: Mix, _ discover: Bool) -> String? {
            Taste.rank(mode, catalog: Catalog(tracks), vectors: audio, online: ["local"],
                       history: [skip], recent: [song("recent"),song("a")],
                       discover: discover, jitter: { 0 }).first?.id
        }
        for mode in [Mix.wave, .continuation] {
            XCTAssertEqual(first(mode, false), "d")
            XCTAssertEqual(first(mode, true), "c")
        }
        XCTAssertEqual(first(.radio("a"), true), "d")
    }

    func testWaveDiscoveryPrefersUnfamiliarTracksWithinTaste() {
        var favorite = song("a")
        favorite.liked = .now
        let tracks = [favorite, song("b"), song("c")]
        let catalog = Catalog(tracks)
        let audio: [String: [Float]] = ["a": [1, 0], "b": [1, 0], "c": [0, 1]]
        func rank(_ mode: Mix) -> [String] {
            Taste.rank(mode, catalog: catalog, vectors: audio, online: ["local"],
                       history: [], recent: [], jitter: { 0 }).map(\.id)
        }
        XCTAssertEqual(rank(.wave).first, "a")
        XCTAssertEqual(rank(.waveDiscovery).first, "b")
        XCTAssertEqual(Set(rank(.waveDiscovery)), Set(tracks.map(\.id)))
    }

    func testManualRepeatAndSkip() {
        let events = [
            Listen(id: "1", trackID: "a", started: .now, seconds: 5, repeated: false, skipped: true),
            Listen(id: "2", trackID: "c", started: .now, seconds: 175, repeated: true, manual: true)
        ]
        let result = Taste.rank(.wave, catalog: Catalog(["a","b","c"].map(song)), vectors: vectors,
                                online: ["local"], history: events, recent: [], jitter: { 0 })
        XCTAssertEqual(result.first?.id, "c")
        XCTAssertEqual(result.last?.id, "a")
    }

    func testCoreMLFromAudioThroughSQLite() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let music = root.appendingPathComponent("music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = music.appendingPathComponent("tone.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160000))
        buffer.frameLength = 160000
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for i in 0..<160000 { samples[i] = 0.3 * sin(Float(i) * (i < 80000 ? 0.1 : 0.5)) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        let library = try Library(directory: root)
        let source = try await library.add(music, automatic: false)
        _ = try await library.scan(source.id) { _ in }
        let snapshot = try await library.snapshot()
        XCTAssertEqual(snapshot.tracks.count, 1)
        let track = try XCTUnwrap(snapshot.tracks.first)
        let plan = try await library.analysisPlan(loudness: true, recommendations: true)
        XCTAssertEqual(plan.loudnessIDs, [track.id])
        XCTAssertEqual(plan.recommendationIDs, [track.id])
        let combined = try await plan.analyze(track, source, 0)
        XCTAssertTrue(combined.indexed, combined.error ?? "")
        let gain = try XCTUnwrap(combined.gain)
        let separate = try await LoudnessScan().run(url)
        XCTAssertEqual(separate.gain, gain)
        let reopened = try Library(directory: root)
        let items = try await reopened.indexItems()
        XCTAssertEqual(items.map(\.ready), [true])
        let reader = try LibrarySQLite(url: root.appendingPathComponent("Library.sqlite"))
        let vector = try XCTUnwrap(reader.audioVectors().values.first)
        XCTAssertEqual(vector.count, 1280)
        XCTAssertEqual(vDSP.dot(vector,vector), 1, accuracy: 0.0001)
        let cached = try await reopened.analysisPlan(loudness: true, recommendations: true)
        XCTAssertTrue(cached.loudnessIDs.isEmpty && cached.recommendationIDs.isEmpty)
        try await reopened.resetAudio()
        let rebuild = try await reopened.analysisPlan(loudness: true, recommendations: true)
        XCTAssertEqual(rebuild.gains[track.id], gain)
        XCTAssertTrue(rebuild.loudnessIDs.isEmpty)
        XCTAssertEqual(rebuild.recommendationIDs, [track.id])
        let result = try await rebuild.analyze(track, source, 0)
        XCTAssertNil(result.gain)
        XCTAssertTrue(result.indexed)
        let rebuilt = try XCTUnwrap(reader.audioVectors().values.first)
        XCTAssertGreaterThan(vDSP.dot(vector, rebuilt), 0.99)
        try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow: 200)], ofItemAtPath: url.path)
        _ = try await reopened.scan(source.id) { _ in }
        let changed = try await reopened.indexItems()
        XCTAssertEqual(changed.map(\.ready), [false])
        try await reopened.save(vector, for: items[0])
        XCTAssertTrue(try reader.audioVectors().isEmpty)
        try await reopened.save(vector, for: changed[0])
        try await reopened.resetAudio()
        XCTAssertTrue(try reader.audioVectors().isEmpty)
    }
}

extension RecommendationTests {
    func testHomeAlbumOrderChangesAfter24Hours() {
        let added = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(AlbumPicks.recentFirst(added: added, now: added.addingTimeInterval(86_399)))
        XCTAssertFalse(AlbumPicks.recentFirst(added: added, now: added.addingTimeInterval(86_400)))
    }

    func testHomeAlbumPicksFollowLocalListeningPeriod() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let morning = Date(timeIntervalSince1970: 8 * 3600)
        let evening = morning.addingTimeInterval(12 * 3600)
        let history = [
            Listen(id: "1", trackID: "a", started: morning, seconds: 180, repeated: false),
            Listen(id: "2", trackID: "c", started: evening, seconds: 180, repeated: false)
        ]
        let catalog = Catalog(["a", "c", "d", "e"].map(song))
        let features: [String: [Float]] = ["a": [1, 0], "c": [0, 1], "d": [1, 0], "e": [0, 1]]
        func picks(_ date: Date, online: Set<String> = ["local"], excluding: String? = nil) async throws -> AlbumPicks {
            try await AlbumPicks.rank(catalog: catalog, history: history, vectors: features, online: online,
                                      now: date.addingTimeInterval(86400), calendar: calendar, excluding: excluding)
        }
        let am = try await picks(morning)
        let pm = try await picks(evening)
        let offline = try await picks(morning, online: [])
        let filtered = try await picks(morning, excluding: song("d").albumKey)
        let noon = try await picks(morning.addingTimeInterval(6 * 3600))
        XCTAssertEqual(am.keys.first, song("d").albumKey)
        XCTAssertEqual(pm.keys.first, song("e").albumKey)
        XCTAssertTrue(offline.keys.isEmpty)
        XCTAssertFalse(filtered.keys.contains(song("d").albumKey))
        XCTAssertFalse(noon.keys.isEmpty)
    }
}

extension RecommendationTests {
    func testHomeCarouselFillsTenAlbumsWithDistinctArtistsFirst() async throws {
        let tracks = (0..<13).map { i in
            var track = song(String(i))
            track.album = "Album \(i)"
            track.artist = "Artist \(i % 4)"
            return track
        }
        let vectors = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, [Float(1), 0]) })
        let listen = Listen(id: "1", trackID: "0", started: Date(), seconds: 180, repeated: false)
        let catalog = Catalog(tracks)
        let result = try await AlbumPicks.rank(catalog: catalog, history: [listen], vectors: vectors,
                                               online: ["local"], now: Date(), excluding: tracks[0].albumKey)
        XCTAssertEqual(Set(result.keys).count, 10)
        XCTAssertEqual(result.keys.count, 10)
        XCTAssertFalse(result.keys.contains(tracks[0].albumKey))
        XCTAssertEqual(Set(result.keys.prefix(4).compactMap { catalog.albums[$0]?.first?.creditedArtist }).count, 4)
    }
}

extension RecommendationTests {
    func testSharedAnalysisPreservesIndependentCaches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let music = root.appendingPathComponent("music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = 44100
        for channel in 0..<2 {
            let samples = try XCTUnwrap(buffer.floatChannelData?[channel])
            samples.update(repeating: 0, count: 44100)
        }
        for i in 0..<4 {
            let url = music.appendingPathComponent("\(i).wav")
            try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        }
        let db = try Library(directory: root)
        let source = try await db.add(music, automatic: false)
        _ = try await db.scan(source.id) { _ in }
        let state = try await db.snapshot()
        let tracks = state.tracks.sorted { $0.path < $1.path }
        guard tracks.count == 4 else { return XCTFail("Expected four tracks") }
        let levels = try await db.loudnessEntries()
        let items = try await db.indexItems()
        for i in [1, 3] {
            let level = try XCTUnwrap(levels.first { $0.id == tracks[i].id })
            _ = try await db.saveGain(0.75, for: level)
        }
        for i in [2, 3] {
            let item = try XCTUnwrap(items.first { $0.id == tracks[i].id })
            try await db.save(nil, for: item)
        }
        let plan = try await db.analysisPlan(loudness: true, recommendations: true)
        XCTAssertEqual(plan.loudnessIDs, [tracks[0].id, tracks[2].id])
        XCTAssertEqual(plan.recommendationIDs, [tracks[0].id, tracks[1].id])
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<3 {
                group.addTask {
                    let result = try await plan.analyze(tracks[index], source, index)
                    XCTAssertNil(result.error)
                    XCTAssertEqual(result.indexed, index != 2)
                    XCTAssertEqual(result.gain, index == 1 ? nil : 1)
                }
            }
            try await group.waitForAll()
        }
        let after = try await db.analysisPlan(loudness: true, recommendations: true)
        XCTAssertTrue(after.loudnessIDs.isEmpty)
        XCTAssertTrue(after.recommendationIDs.isEmpty)
        XCTAssertEqual(after.gains[tracks[1].id], 0.75)
        XCTAssertEqual(after.gains[tracks[3].id], 0.75)
    }

    func testSharedAnalysisCancellation() async throws {
        let scan = LoudnessScan()
        scan.cancel()
        do {
            _ = try await scan.run(URL(fileURLWithPath: "/unused"), sampling: 180)
            XCTFail("Cancelled scan started")
        } catch is CancellationError {}
    }
}
