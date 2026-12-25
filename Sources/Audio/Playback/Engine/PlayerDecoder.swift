import AVFAudio
import AudioSupport
import Foundation
import RiffvelioDiagnostics

/// A temporary decode belongs to one open file. It also gets cleaned up when an
/// obsolete loading task completes after the user has selected another track.
final class PlayerAudio: @unchecked Sendable {
    let player: PlaybackFile
    // Keep the correction paired with the decoded audio, including during crossfade.
    let gain: Double?
    let preamp: Double
    private let temporaryURL: URL?
    var converted: Bool { temporaryURL != nil }

    fileprivate init(url: URL, temporary: Bool = false, gain: Double?, preamp: Double = 1, streaming: Bool = false) throws {
        self.gain = gain
        self.preamp = preamp
        player = try PlaybackFile(url: url, streamingGain: streaming ? (gain ?? 1) : nil)
        guard player.duration.isFinite, player.duration > 0 else { throw PlayerDecoder.Failure.unreadable }
        temporaryURL = temporary ? url : nil
    }

    // Exclude the master level and crossfade envelope from the displayed correction.
    func effectiveGain(volume: Double, enabled: Bool) -> Double {
        let target = enabled ? (gain ?? 1) : 1
        if player.isStreaming { return target }
        return volume > 0 ? min(target, preamp / volume) : target
    }

    deinit {
        if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) }
    }
}

/// AVAudioPlayer streams local files directly. If Core Audio rejects a codec,
/// decode that one track to a seekable PCM file without touching the source.
final class PlayerDecoder: @unchecked Sendable {
    typealias Failure = AudioDecodingError

    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?

    func cancel() {
        lock.withLock {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }

    private func checkCancellation() throws {
        if lock.withLock({ cancelled }) { throw CancellationError() }
    }

    // Only called on a background worker. The AVAudioPlayer is handed off to
    // the main actor once, before playback, delegate or timer setup.
    func open(_ url: URL, convert: Bool = false, gain: Double? = nil, streaming: Bool = false,
              trace suppliedTrace: DiagnosticTrace? = nil) throws -> PlayerAudio {
        let trace = suppliedTrace ?? Diagnostics.shared.begin(.playback)
        return try trace.run(.open) {
            try openFile(url, convert: convert, gain: gain, streaming: streaming, trace: trace)
        }
    }

    private func openFile(_ url: URL, convert: Bool, gain: Double?, streaming: Bool,
                          trace: DiagnosticTrace) throws -> PlayerAudio {
        if streaming && !convert {
            try checkCancellation()
            do { return try PlayerAudio(url: url, gain: gain, preamp: gain ?? 1, streaming: true) }
            catch {
                trace.failed(.open, error: error)
                trace.note(.open, outcome: .fallback)
            }
        }
        // AVAudioPlayer only attenuates. Apply positive gain during lossless PCM preparation.
        if let gain, gain > 1 {
            do { return try decode(url, convert: true, gain: gain, preamp: gain, trace: trace) }
            catch {
                trace.failed(.decode, error: error)
                try checkCancellation()
                trace.note(.decode, outcome: .fallback)
            }
        }
        return try decode(url, convert: convert, gain: gain, preamp: 1, trace: trace)
    }

    private func decode(_ url: URL, convert: Bool, gain: Double?, preamp: Double, trace: DiagnosticTrace) throws -> PlayerAudio {
        try checkCancellation()
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing }
        if !convert {
            do { return try PlayerAudio(url: url, gain: gain) }
            catch {
                trace.failed(.open, error: error)
                trace.note(.open, outcome: .fallback)
            }
        }
        try checkCancellation()
        guard let executable = AudioTools.url("ffmpeg") else { throw Failure.noDecoder }

        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("Riffvelio-\(UUID().uuidString).caf")
        do {
            let ffmpeg = Process()
            ffmpeg.executableURL = executable
            ffmpeg.standardInput = FileHandle.nullDevice
            ffmpeg.standardOutput = FileHandle.nullDevice
            ffmpeg.standardError = FileHandle.nullDevice
            ffmpeg.arguments = [
                "-nostdin", "-v", "error", "-n", "-protocol_whitelist", "file",
                "-i", url.path, "-map", "0:a:0", "-map_metadata", "-1",
                "-vn", "-sn", "-dn", "-af", "volume=\(preamp):precision=double", "-c:a", "pcm_s24le", "-f", "caf", output.path
            ]
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try ffmpeg.run()
                process = ffmpeg
            }
            ffmpeg.waitUntilExit()
            lock.withLock { process = nil }
            try checkCancellation()
            guard ffmpeg.terminationStatus == 0 else {
                trace.failed(.decode, failure: .decoding, metrics: [.code: Int(ffmpeg.terminationStatus)])
                throw Failure.unreadable
            }
            return try PlayerAudio(url: output, temporary: true, gain: gain, preamp: preamp)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }
}
