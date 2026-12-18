import AVFAudio
import Foundation

/// A temporary decode belongs to one open file. It also gets cleaned up when an
/// obsolete loading task completes after the user has selected another track.
final class PlayerAudio: @unchecked Sendable {
    let player: AVAudioPlayer
    private let temporaryURL: URL?
    var converted: Bool { temporaryURL != nil }

    fileprivate init(url: URL, temporary: Bool = false) throws {
        player = try AVAudioPlayer(contentsOf: url)
        guard player.duration.isFinite, player.duration > 0 else { throw PlayerDecoder.Failure.unreadable }
        temporaryURL = temporary ? url : nil
    }

    deinit {
        if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) }
    }
}

/// AVAudioPlayer streams local files directly. If Core Audio rejects a codec,
/// decode that one track to a seekable PCM file without touching the source.
final class PlayerDecoder: @unchecked Sendable {
    enum Failure: LocalizedError {
        case missing, noDecoder, unreadable

        var errorDescription: String? {
            switch self {
            case .missing: return "Файл недоступен. Проверьте подключение диска."
            case .noDecoder: return "Для этого формата нужен FFmpeg."
            case .unreadable: return "Не удалось декодировать аудио. Проверьте файл и свободное место."
            }
        }
    }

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
    func open(_ url: URL, convert: Bool = false) throws -> PlayerAudio {
        try checkCancellation()
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing }
        if !convert, let file = try? PlayerAudio(url: url) { return file }
        try checkCancellation()
        guard let executable = AudioTools.url("ffmpeg") else { throw Failure.noDecoder }

        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("Riff-\(UUID().uuidString).caf")
        do {
            let ffmpeg = Process()
            ffmpeg.executableURL = executable
            ffmpeg.standardInput = FileHandle.nullDevice
            ffmpeg.standardOutput = FileHandle.nullDevice
            ffmpeg.standardError = FileHandle.nullDevice
            ffmpeg.arguments = [
                "-nostdin", "-v", "error", "-n", "-protocol_whitelist", "file",
                "-i", url.path, "-map", "0:a:0", "-map_metadata", "-1",
                "-vn", "-sn", "-dn", "-c:a", "pcm_s24le", "-f", "caf", output.path
            ]
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try ffmpeg.run()
                process = ffmpeg
            }
            ffmpeg.waitUntilExit()
            lock.withLock { process = nil }
            try checkCancellation()
            guard ffmpeg.terminationStatus == 0 else { throw Failure.unreadable }
            return try PlayerAudio(url: output, temporary: true)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }
}
