import AVFAudio
import XCTest
@testable import RiffPlayback

final class StreamingGainTests: XCTestCase {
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
