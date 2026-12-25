import AVFAudio
import Foundation
import XCTest
@testable import AudioSupport
@testable import RiffvelioDomain
@testable import RiffvelioPlayback

final class PlayerTests: XCTestCase {
    private func track(_ id: String) -> Track {
        Track(id: id, sourceID: "test", path: id, title: id, artist: "", album: "",
              albumArtist: "", genre: "", year: 0, disc: 0, number: 0,
              duration: 30, artwork: nil, added: .distantPast, liked: nil)
    }

    func testCollectionMatchesQueue() {
        var queue = PlayerQueue()
        let a = track("a"), b = track("b")
        queue.replace(with: [a, b, a], at: 0)
        XCTAssertTrue(queue.matches([a, b, a]))
        XCTAssertFalse(queue.matches([b, a, a]))
        queue.toggleShuffle()
        XCTAssertTrue(queue.matches([b, a, a]))
        XCTAssertFalse(queue.matches([a, b, b]))
        XCTAssertFalse(queue.matches([a, b]))
    }

    func testReorderPreservesCurrentOccurrenceAndSnapshot() throws {
        var queue = PlayerQueue()
        let a = track("a"), b = track("b"), c = track("c")
        queue.replace(with: [a, b, a, c], at: 2)
        let revision = queue.revision
        XCTAssertFalse(queue.move(from: 2, to: 3))
        XCTAssertFalse(queue.move(from: -1, to: 0))
        XCTAssertEqual(queue.revision, revision)
        XCTAssertTrue(queue.move(from: 0, to: 4))
        XCTAssertEqual(queue.tracks.map(\.id), ["b", "a", "c", "a"])
        XCTAssertEqual(queue.index, 1)
        XCTAssertEqual(queue.current?.id, "a")
        XCTAssertEqual(queue.nextIndex(repeating: .off, automatic: true), 2)
        XCTAssertTrue(queue.move(from: 1, to: 4))
        XCTAssertEqual(queue.index, 3)
        XCTAssertEqual(queue.current?.id, "a")
        let restored = try XCTUnwrap(PlayerQueue(queue.snapshot, catalog: ["a": a, "b": b, "c": c]))
        XCTAssertEqual(restored.tracks.map(\.id), ["b", "c", "a", "a"])
        XCTAssertEqual(restored.index, 3)
        var copy = restored
        copy.toggleShuffle()
        copy.toggleShuffle()
        XCTAssertEqual(copy.tracks.map(\.id), restored.tracks.map(\.id))
    }

    func testReorderKeepsManualRequestsWithOccurrences() {
        var queue = PlayerQueue()
        queue.replace(with: [track("a"), track("b")], at: 0)
        queue.append(track("b"), manual: true)
        XCTAssertTrue(queue.move(from: 2, to: 1))
        queue.select(1)
        XCTAssertTrue(queue.consumeManualRequest())
        queue.select(2)
        XCTAssertFalse(queue.consumeManualRequest())
    }

    @MainActor
    func testCrossfade() async throws {
        let suite = "RiffvelioFade-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        XCTAssertEqual(player.crossfade, 0)
        player.crossfade = 15
        XCTAssertEqual(Player(systemIntegration: false, defaults: defaults).crossfade, 12)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url)
        let probe = try AVAudioPlayer(contentsOf: url)
        guard probe.prepareToPlay() else { throw XCTSkip("Нет доступа к Core Audio") }
        probe.stop()
        player.volume = 0
        player.resolve = { _ in url }
        player.onError = { XCTFail($0) }
        var second: Listen?
        player.onListen = { if $0.trackID == "b" { second = $0 } }
        player.play([track("a")], at: 0)
        player.enqueue(track("b"), next: true)
        for _ in 0..<100 where player.overlap == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(player.overlap, 0)
        XCTAssertLessThanOrEqual(player.overlap, 0.5)
        player.pause()
        try await Task.sleep(for: .milliseconds(550))
        player.resume()
        for _ in 0..<100 where player.index == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(player.index, 1)
        XCTAssertGreaterThan(player.elapsed, 0.2)
        XCTAssertEqual(player.overlap, 0)
        player.pause()
        XCTAssertEqual(second?.manual, true)
    }

    func testManualRequestBelongsToOneOccurrence() {
        var queue = PlayerQueue()
        queue.replace(with: [track("a"), track("b")], at: 0)
        queue.append(track("b"), manual: true)
        queue.insertNext(track("b"))
        XCTAssertFalse(queue.consumeManualRequest())
        queue.toggleShuffle()
        queue.toggleShuffle()
        queue.select(1)
        XCTAssertTrue(queue.consumeManualRequest())
        XCTAssertFalse(queue.consumeManualRequest())
        queue.remove(at: 1)
        XCTAssertFalse(queue.consumeManualRequest())
        queue.select(2)
        XCTAssertTrue(queue.consumeManualRequest())
        queue.insertNext(track("c"))
        queue.remove(at: 3)
        queue.append(track("c"))
        queue.select(3)
        XCTAssertFalse(queue.consumeManualRequest())
    }

    func testInsertNextAndAppend() {
        var queue = PlayerQueue()
        queue.insertNext(track("a"))
        XCTAssertEqual(queue.current?.id, "a")
        queue.append(track("b"))
        queue.insertNext(track("c"))
        queue.append(track("d"))
        XCTAssertEqual(queue.tracks.map(\.id), ["a", "c", "b", "d"])
        queue.select(1)
        queue.toggleShuffle()
        queue.insertNext(track("b"))
        queue.insertNext(track("e"))
        XCTAssertEqual(queue.tracks.prefix(3).map(\.id), ["c", "e", "b"])
        queue.toggleShuffle()
        XCTAssertEqual(queue.index, 1)
        XCTAssertEqual(queue.tracks.map(\.id), ["a", "c", "e", "b", "b", "d"])
    }

    func testShuffleWithDuplicatesAndQueueEdits() {
        var queue = PlayerQueue()
        queue.replace(with: ["a", "b", "c", "a", "d"].map(track), at: 3)
        queue.toggleShuffle()
        XCTAssertEqual(queue.index, 0)
        XCTAssertEqual(queue.current?.id, "a")
        queue.append(track("e"))
        queue.remove(at: queue.tracks.firstIndex(where: { $0.id == "b" })!)
        queue.toggleShuffle()
        XCTAssertEqual(queue.tracks.map(\.id), ["a", "c", "a", "d", "e"])
        XCTAssertEqual(queue.index, 2)
        queue.remove(at: 0)
        XCTAssertEqual(queue.index, 1)
        XCTAssertEqual(queue.current?.id, "a")
        while !queue.tracks.isEmpty { queue.remove(at: 0) }
        XCTAssertNil(queue.current)
        queue.append(track("new"))
        XCTAssertEqual(queue.current?.id, "new")
    }

    func testRepeatOneDoesNotOverrideExplicitNext() {
        var queue = PlayerQueue()
        queue.replace(with: ["a", "b"].map(track), at: 0)
        XCTAssertEqual(queue.nextIndex(repeating: .one, automatic: true), 0)
        XCTAssertEqual(queue.nextIndex(repeating: .one, automatic: false), 1)
        queue.select(1)
        XCTAssertEqual(queue.nextIndex(repeating: .all, automatic: true), 0)
        XCTAssertNil(queue.nextIndex(repeating: .off, automatic: true))
    }

    func testHistoryExcludesSeeksAndResumesSameSession() throws {
        var clock = PlayerSession(trackID: "x", position: 0, repeated: true)
        clock.sample(3)
        XCTAssertNil(clock.checkpoint(force: false))
        let paused = try XCTUnwrap(clock.checkpoint(force: true))
        XCTAssertEqual(paused.seconds, 3)
        XCTAssertNil(clock.checkpoint(force: true))
        clock.rebase(to: 50)
        clock.sample(52)
        clock.rebase(to: 1)
        clock.sample(4)
        let resumed = try XCTUnwrap(clock.checkpoint(force: false))
        XCTAssertEqual(resumed.seconds, 8)
        XCTAssertEqual(resumed.id, paused.id)
        XCTAssertTrue(resumed.repeated)
        clock.sample(.nan)
        clock.sample(0)
        XCTAssertNil(clock.checkpoint(force: true))
    }

    @MainActor
    func testDisconnectedDiskKeepsQueueAndAllowsCancellingAutoResume() async throws {
        let suite = "RiffvelioPlayerTest-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        player.onListen = { _ in XCTFail("No audio was played") }
        player.volume = 0.4
        player.toggleMute()
        XCTAssertEqual(player.volume, 0)
        player.toggleMute()
        XCTAssertEqual(player.volume, 0.4)
        player.volume = 2
        XCTAssertEqual(player.volume, 1)
        player.volume = .nan
        XCTAssertEqual(player.volume, 0)
        player.play(["a", "b"].map(track), at: 1)
        XCTAssertTrue(player.waiting)
        XCTAssertTrue(player.willResume)
        XCTAssertFalse(player.playing)
        player.seek(12)
        player.refreshAvailability()
        XCTAssertEqual(player.elapsed, 12)
        XCTAssertEqual(player.current?.id, "b")
        XCTAssertEqual(player.queue.count, 2)
        player.toggle()
        player.resolve = { _ in URL(fileURLWithPath: "/tmp/unused.wav") }
        player.refreshAvailability()
        XCTAssertFalse(player.waiting)
        XCTAssertFalse(player.willResume)
        XCTAssertFalse(player.loading)
        XCTAssertEqual(player.elapsed, 12)
    }

    private func writeSilence(at url: URL, seconds: UInt32 = 1) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let frames: AVAudioFrameCount = 44100 * seconds
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        samples.update(repeating: 0, count: Int(frames))
        let output = try AVAudioFile(forWriting: url, settings: format.settings)
        try output.write(from: buffer)
    }

    func testDecodeCancelsAndCleansUpTemporaryPCM() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioTest-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url)
        let cancelled = PlayerDecoder()
        cancelled.cancel()
        XCTAssertThrowsError(try cancelled.open(url)) { XCTAssertTrue($0 is CancellationError) }
        let direct = try PlayerDecoder().open(url)
        XCTAssertFalse(direct.converted)
        XCTAssertEqual(direct.player.duration, 1, accuracy: 0.01)
        guard AudioTools.url("ffmpeg") != nil else { return }
        var file: PlayerAudio? = try PlayerDecoder().open(url, convert: true)
        let temp = try XCTUnwrap(file?.player.url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertNotEqual(url, temp)
        file = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor
    func testLocalFormatQueue() async throws {
        guard let executable = AudioTools.url("ffmpeg") else {
            throw XCTSkip("Для создания тестовых файлов нужен FFmpeg")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioFormats-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = ["silent.wav", "silent.flac", "silent.mp3", "aac.m4a", "alac.m4a", "silent.aac",
                     "silent.aiff", "silent.ogg", "silent.opus", "silent.wma"]
        let process = Process()
        process.executableURL = executable
        var args = ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo:d=0.4"]
        for file in files {
            if file == "alac.m4a" { args += ["-c:a", "alac"] }
            args.append(directory.appendingPathComponent(file).path)
        }
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let probe = try AVAudioPlayer(contentsOf: directory.appendingPathComponent(files[0]))
        probe.volume = 0
        guard probe.prepareToPlay() else { throw XCTSkip("Нет доступа к аудиовыходу Core Audio") }
        probe.stop()

        let suite = "RiffvelioPlayerTest-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        var heard: [String] = []
        player.onListen = { event in
            XCTAssertEqual(event.seconds, 0.4, accuracy: 0.1, event.trackID)
            heard.append(event.trackID)
        }
        player.onError = { XCTFail($0) }
        player.resolve = { directory.appendingPathComponent($0.path) }
        player.volume = 0
        player.play(files.map(track), at: 0)
        for _ in 0..<300 where player.willResume { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(heard, files)
        XCTAssertFalse(player.willResume)
    }

    @MainActor
    func testSilentPlaybackAcrossReconnect() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioTest-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url)
        let probe = try AVAudioPlayer(contentsOf: url)
        probe.volume = 0
        guard probe.prepareToPlay() else { throw XCTSkip("Нет доступа к аудиовыходу Core Audio") }
        probe.stop()

        let suite = "RiffvelioPlayerTest-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        var online = true
        var events: [String: Listen] = [:]
        player.onListen = { events[$0.id] = $0 }
        player.onError = { XCTFail($0) }
        player.resolve = { _ in online ? url : nil }
        player.volume = 0
        player.play([track("silence")], at: 0)
        for _ in 0..<80 where !player.playing { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(player.playing)
        try await Task.sleep(for: .milliseconds(180))
        player.pause()
        let paused = player.elapsed
        XCTAssertGreaterThan(paused, 0)
        player.seek(0.5)
        player.resume()
        try await Task.sleep(for: .milliseconds(125))
        online = false
        player.refreshAvailability()
        XCTAssertTrue(player.waiting)
        XCTAssertFalse(player.playing)
        XCTAssertGreaterThan(player.elapsed, 0.5)
        online = true
        player.refreshAvailability()
        for _ in 0..<100 where player.willResume { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertFalse(player.waiting)
        XCTAssertFalse(player.willResume)
        XCTAssertEqual(events.count, 1)
        let event = try XCTUnwrap(events.values.first)
        XCTAssertEqual(event.seconds, paused + 0.5, accuracy: 0.04)
    }

    @MainActor
    func testRadioKeepsPlayingSession() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Radio-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url, seconds: 6)
        let player = Player(systemIntegration: false)
        defer { player.shutdown() }
        player.resolve = { _ in url }
        player.radioTracks = { _, _ in [self.track("next")] }
        var events = [String: Listen]()
        player.onListen = { events[$0.id] = $0 }
        let seed = track("seed")
        player.play([track("old"), seed], at: 1)
        for _ in 0..<80 where !player.playing { try await Task.sleep(for: .milliseconds(25)) }
        let audio = try XCTUnwrap(player.audio?.player)
        try await Task.sleep(for: .milliseconds(250))
        player.seek(2)
        let before = try XCTUnwrap(events.values.first)
        player.radio(seed)
        for _ in 0..<80 where player.queue.count != 2 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.queue.map(\.id), ["seed", "next"])
        XCTAssertEqual(player.index, 0)
        XCTAssertTrue(player.playing)
        XCTAssertTrue(player.audio?.player === audio)
        try await Task.sleep(for: .milliseconds(200))
        player.pause()
        XCTAssertGreaterThan(player.elapsed, 2)
        XCTAssertEqual(events.count, 1)
        let after = try XCTUnwrap(events[before.id])
        XCTAssertGreaterThan(after.seconds, before.seconds)
        XCTAssertFalse(after.skipped)
    }

    @MainActor
    func testRecommendationTransitions() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Mix-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url)
        let suite = "Mix-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        player.volume = 0
        player.resolve = { _ in url }
        var modes = [Mix]()
        player.suggest = { mode, recent in
            modes.append(mode)
            return self.track("generated-\(modes.count)")
        }
        player.autoContinue = true
        player.play([track("a"), track("b")], at: 0)
        player.next()
        XCTAssertTrue(modes.isEmpty)
        for _ in 0..<120 where player.current?.id == "b" { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(player.current?.id, "generated-1")
        XCTAssertEqual(modes, [.continuation])
        player.radioTracks = { seed, recent in
            XCTAssertEqual(recent.last?.id, seed.id)
            return (1...24).map { self.track("radio-\($0)") }
        }
        player.radio(track("seed"))
        for _ in 0..<40 where player.queue.count != 25 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.queue.map(\.id), ["seed"] + (1...24).map { "radio-\($0)" })
        XCTAssertEqual(player.mix, .radio("seed"))
        player.autoContinue = false
        player.play(at: 24)
        XCTAssertNil(player.nextTarget(automatic: true))
        player.next()
        XCTAssertFalse(player.willResume)
        player.autoContinue = true
        player.play(at: 24)
        player.next()
        for _ in 0..<40 where player.queue.count == 25 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.current?.id, "generated-2")
        XCTAssertEqual(player.mix, .continuation)
        player.wave()
        for _ in 0..<40 where player.mix != .wave { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(modes.last, .wave)
        XCTAssertEqual(player.current?.id, "generated-3")
        player.stopForQueue()
        player.next()
        XCTAssertNil(player.mix)
        XCTAssertFalse(player.willResume)
    }
}

extension PlayerTests {
    @MainActor
    func testRestoreAlbumAndClearQueue() throws {
        let suite = "Resume-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let catalog = ["a": track("a"), "b": track("b")]
        let first = Player(systemIntegration: false, defaults: defaults)
        first.resumeDirectory = directory
        first.play([track("a"), track("b"), track("a")], at: 2)
        first.toggleShuffle()
        first.seek(14.25)
        let order = first.queue.map(\.id)
        first.shutdown()

        let second = Player(systemIntegration: false, defaults: defaults)
        second.resumeDirectory = directory
        second.restore(catalog: catalog, history: [], recommendations: false)
        XCTAssertEqual(second.queue.map(\.id), order)
        XCTAssertTrue(second.waiting)
        XCTAssertFalse(second.willResume)
        XCTAssertEqual(second.elapsed, 14.25)
        second.toggleShuffle()
        XCTAssertEqual(second.index, 2)
        while !second.queue.isEmpty { second.remove(at: 0) }
        second.shutdown()
        let third = Player(systemIntegration: false, defaults: defaults)
        third.resumeDirectory = directory
        third.restore(catalog: catalog, history: [], recommendations: false)
        XCTAssertNil(third.current)
    }

    @MainActor
    func testWaveResumeWithoutShutdown() async throws {
        let suite = "Wave-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent("audio.wav")
        try writeSilence(at: url, seconds: 4)
        let first = Player(systemIntegration: false, defaults: defaults)
        defer { first.shutdown() }
        first.resumeDirectory = directory
        first.volume = 0
        first.resolve = { _ in url }
        first.suggest = { _, _ in self.track("a") }
        first.wave()
        let cursor = directory.appendingPathComponent("Position.json")
        for _ in 0..<150 where !FileManager.default.fileExists(atPath: cursor.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let second = Player(systemIntegration: false, defaults: defaults)
        defer { second.shutdown() }
        second.resumeDirectory = directory
        second.resolve = { _ in url }
        second.restore(catalog: ["a": track("a")], history: [], recommendations: true)
        XCTAssertFalse(second.willResume)
        XCTAssertEqual(second.mix, .wave)
        XCTAssertGreaterThanOrEqual(second.elapsed, 1)
        XCTAssertLessThanOrEqual(first.elapsed - second.elapsed, 1.3)
        first.shutdown()
        second.suggest = { mode, recent in
            XCTAssertEqual(mode, .wave)
            XCTAssertEqual(recent.last?.id, "a")
            return self.track("b")
        }
        second.resume()
        for _ in 0..<80 where !second.playing { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(second.playing)
        XCTAssertGreaterThanOrEqual(second.elapsed, 1)
        second.next()
        for _ in 0..<80 where second.index == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(second.queue.map(\.id), ["a", "b"])
    }
}

extension PlayerTests {
    @MainActor
    func testManualSelectionCancelsPendingRecommendation() async throws {
        let player = Player(systemIntegration: false)
        defer { player.shutdown() }
        var pending: CheckedContinuation<[Track], Never>?
        player.radioTracks = { _, _ in await withCheckedContinuation { pending = $0 } }
        player.radio(track("seed"))
        for _ in 0..<100 where pending == nil { await Task.yield() }
        let request = try XCTUnwrap(pending)
        player.play([track("manual")], at: 0)
        request.resume(returning: [track("stale")])
        await Task.yield()
        XCTAssertNil(player.mix)
        XCTAssertEqual(player.queue.map(\.id), ["manual"])
        XCTAssertTrue(player.willResume)
    }

    @MainActor
    func testRepeatAndContinuationTargets() throws {
        let suite = "Targets-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        player.autoContinue = true
        player.play([track("a"), track("b")], at: 0)
        XCTAssertEqual(player.nextTarget(automatic: true), .queued(1))
        player.next()
        XCTAssertEqual(player.nextTarget(automatic: true), .recommendation(.continuation))
        player.cycleRepeat()
        XCTAssertEqual(player.nextTarget(automatic: true), .queued(0))
        player.cycleRepeat()
        XCTAssertEqual(player.nextTarget(automatic: true), .queued(1))
        XCTAssertNil(player.nextTarget(automatic: false))
        player.next()
        XCTAssertEqual(player.index, 0)
        XCTAssertFalse(player.willResume)
    }

    @MainActor
    func testCrossfadeCommitsRecommendationOnce() async throws {
        let suite = "FadeMix-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(at: url)
        let player = Player(systemIntegration: false, defaults: defaults)
        defer { player.shutdown() }
        player.volume = 0
        player.crossfade = 1
        player.autoContinue = true
        player.resolve = { _ in url }
        player.suggest = { _, _ in self.track("generated") }
        player.play([track("seed")], at: 0)
        for _ in 0..<100 where player.overlap == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(player.overlap, 0)
        XCTAssertEqual(player.queue.count, 1)
        XCTAssertEqual(player.recommendations.mixProgress, 0)
        for _ in 0..<100 where player.index == 0 { try await Task.sleep(for: .milliseconds(20)) }
        player.pause()
        XCTAssertEqual(player.queue.map(\.id), ["seed", "generated"])
        XCTAssertEqual(player.mix, .continuation)
        XCTAssertEqual(player.recommendations.mixProgress, 1)
        XCTAssertGreaterThan(player.elapsed, 0.2)
    }
}

extension PlayerTests {
    @MainActor
    func testAnalysisOnlyChangesGainOnNextLoad() async throws {
        let suite = "Gain-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).wav")
        let player = Player(systemIntegration: false, defaults: defaults)
        defer {
            player.shutdown()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url)
        }
        try writeSilence(at: url, seconds: 6)
        player.resolve = { _ in url }
        player.normalizationEnabled = true
        player.volume = 0.8
        player.play([track("song")], at: 0)
        for _ in 0..<100 where !player.playing { try await Task.sleep(for: .milliseconds(20)) }
        let first = try XCTUnwrap(player.audio?.player)
        XCTAssertEqual(player.normalizationState, .unmeasured)
        player.gains["song"] = 0.5
        XCTAssertEqual(player.normalizationState, .unmeasured)
        player.pause()
        player.resume()
        XCTAssertEqual(first.volume, 0.8, accuracy: 0.001)
        player.volume = 0.6
        XCTAssertEqual(first.volume, 0.6, accuracy: 0.001)
        player.play(at: 0)
        for _ in 0..<100 where player.normalizationState != .applied(decibels: 20 * log10(0.5)) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let second = try XCTUnwrap(player.audio?.player)
        if second.isStreaming {
            XCTAssertEqual(second.volume, 0.6, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(second.correctionDecibels), Float(20 * log10(0.5)), accuracy: 0.001)
        } else {
            XCTAssertEqual(second.volume, 0.3, accuracy: 0.001)
        }
        XCTAssertEqual(player.normalizationState, .applied(decibels: 20 * log10(0.5)))
        player.normalizationEnabled = false
        XCTAssertEqual(player.normalizationState, .disabled)
        if second.isStreaming {
            XCTAssertEqual(try XCTUnwrap(second.correctionDecibels), 0, accuracy: 0.001)
        }
    }
}
