import AVFAudio
import RiffvelioDiagnostics
import XCTest
@testable import RiffvelioPlayback

final class StreamingGainTests: XCTestCase {
    @MainActor
    func testMixerTapReportsRenderedFrames() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88200)!
            buffer.frameLength = 88200
            for channel in 0..<2 { buffer.floatChannelData![channel].initialize(repeating: 0, count: 88200) }
            try file.write(from: buffer)
        }
        let journal = Diagnostics(directory: nil)
        let rendered = expectation(description: "rendered frames")
        journal.setSink { record in
            if record.event == .playbackRenderSample { rendered.fulfill() }
        }
        let stream = try StreamingGainPrototype(url: url, correction: 1, renderProbe: AudioRenderProbe(journal: journal))
        defer { stream.close() }
        do { try stream.play() }
        catch { throw XCTSkip("Нет доступа к аудиовыходу") }
        Thread.sleep(forTimeInterval: 0.6)
        stream.pause()
        wait(for: [rendered], timeout: 5)
        journal.setSink(nil)
        let records = try journal.export().split(separator: 10).map {
            try JSONDecoder().decode(DiagnosticRecord.self, from: Data($0))
        }
        let sample = try XCTUnwrap(records.first { $0.event == .playbackRenderSample })
        XCTAssertGreaterThan(sample.metrics[.frameCount] ?? 0, 0)
        XCTAssertGreaterThan(sample.metrics[.bufferCount] ?? 0, 0)
    }

    @MainActor
    func testConfigurationChangeRestartsOnlyPlayingStream() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441000)!
            buffer.frameLength = 441000
            try file.write(from: buffer)
        }
        let stream = try StreamingGainPrototype(url: url, correction: 1)
        defer { stream.close() }
        try stream.seek(2)
        do { try stream.play() }
        catch { throw XCTSkip("Нет доступа к аудиовыводу") }
        stream.engine.stop()
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: stream.engine)
        XCTAssertTrue(stream.engine.isRunning)
        XCTAssertGreaterThanOrEqual(stream.position, 1.9)
        stream.pause()
        let pausedPosition = stream.position
        XCTAssertFalse(stream.engine.isRunning)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: stream.engine)
        XCTAssertFalse(stream.engine.isRunning)
        XCTAssertEqual(stream.position, pausedPosition, accuracy: 0.001)
        try stream.play()
        XCTAssertTrue(stream.engine.isRunning)
        XCTAssertGreaterThanOrEqual(stream.position, pausedPosition - 0.1)
    }

    func testStreamingNormalizationControlsCorrectionSeparatelyFromVolume() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
            buffer.frameLength = 44100
            try file.write(from: buffer)
        }
        for gain in [0.5, 1.5] {
            let audio = try PlayerDecoder().open(url, gain: gain, streaming: true)
            let file = audio.player
            XCTAssertTrue(file.isStreaming)
            XCTAssertEqual(try XCTUnwrap(file.correctionDecibels), 0, accuracy: 0.001)
            file.volume = 0.6
            file.setNormalizationEnabled(true)
            XCTAssertEqual(try XCTUnwrap(file.correctionDecibels), Float(20 * log10(gain)), accuracy: 0.001)
            XCTAssertEqual(file.volume, 0.6, accuracy: 0.001)
            file.setNormalizationEnabled(false)
            XCTAssertEqual(try XCTUnwrap(file.correctionDecibels), 0, accuracy: 0.001)
            XCTAssertEqual(file.volume, 0.6, accuracy: 0.001)
            file.stop()
        }
    }

    func testStreamingOpenSeekAndCancellation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
            buffer.frameLength = 44100
            try file.write(from: buffer)
        }
        let decoder = PlayerDecoder()
        let audio = try decoder.open(url, gain: 1.3, streaming: true)
        XCTAssertFalse(audio.converted)
        XCTAssertEqual(audio.player.duration, 1, accuracy: 0.01)
        audio.player.currentTime = 0.5
        XCTAssertEqual(audio.player.currentTime, 0.5, accuracy: 0.01)
        audio.player.setVolume(0.4, fadeDuration: 0)
        XCTAssertEqual(audio.player.volume, 0.4)
        audio.player.stop()
        decoder.cancel()
        XCTAssertThrowsError(try decoder.open(url, gain: 1.3, streaming: true))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["tone.wav"])
    }
}
