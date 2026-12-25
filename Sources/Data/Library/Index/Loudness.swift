import AudioSupport
import Foundation
import RiffvelioDiagnostics
import RiffvelioDomain

struct LoudnessEntry: Sendable {
    let id: String
    let stamp: String
    let gain: Double?
}

extension Library {
    func loudnessEntries() throws -> [LoudnessEntry] {
        try db.query("""
            SELECT t.id, \(Self.audioStampSQL), l.gain
            FROM current_tracks t LEFT JOIN loudness l
            ON l.track_id=t.id AND \(Self.audioPartSQL("l.stamp"))=(\(Self.audioStampSQL))
            """) { row in
            LoudnessEntry(id: row.text(0), stamp: row.text(1), gain: row.isNull(2) ? nil : row.real(2))
        }
    }

    func saveGain(_ gain: Double?, for entry: LoudnessEntry) throws -> Double? {
        try Task.checkCancellation()
        guard let result = gain else { return nil }
        // A rescan may have replaced the file while FFmpeg was reading it.
        return try db.query("""
            INSERT OR REPLACE INTO loudness(track_id,stamp,gain)
            SELECT t.id,?,? FROM current_tracks t WHERE t.id=? AND (\(Self.audioStampSQL))=?
            RETURNING gain
            """, [.text(entry.stamp), .real(result), .text(entry.id), .text(entry.stamp)]) { $0.real(0) }.first
    }
}

final class LoudnessScan: @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.withLock {
            cancelled = true
            if process.isRunning { process.terminate() }
        }
    }

    struct Output: Sendable {
        let gain: Double?
        let windows: [Data]
    }

    // Drain both pipes concurrently. A full stderr pipe must never block the PCM stream.
    private func read<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: body()) }
        }
    }

    func run(_ url: URL, sampling duration: Double? = nil, trace: DiagnosticTrace? = nil) async throws -> Output {
        guard let tool = AudioTools.url("ffmpeg") else { throw AudioDecodingError.noDecoder }
        let exited = DispatchGroup()
        let log = Pipe()
        let pcm = duration == nil ? nil : Pipe()
        return try await withTaskCancellationHandler {
            try lock.withLock {
                guard !cancelled else { throw CancellationError() }
                process.executableURL = tool
                process.qualityOfService = .utility
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = pcm ?? FileHandle.nullDevice
                process.standardError = log
                var args = ["-nostdin", "-hide_banner", "-nostats", "-xerror",
                    "-threads", "1", "-filter_threads", "1",
                    "-protocol_whitelist", "file", "-i", url.path, "-map", "0:a:0",
                    "-af", "ebur128=peak=true:framelog=verbose", "-threads", "1", "-f", "null", "-"]
                if pcm != nil {
                    // Both outputs share one decoder. Never downmix the loudness branch.
                    args += ["-map", "0:a:0", "-ac", "1", "-ar", "16000", "-threads", "1", "-f", "f32le", "pipe:1"]
                }
                process.arguments = args
                // Launch and pipe draining may run on different threads. Do not rely on
                // the launch thread's run loop to deliver waitUntilExit().
                exited.enter()
                process.terminationHandler = { _ in exited.leave() }
                do { try process.run() }
                catch { exited.leave(); throw error }
            }
            async let report = read { log.fileHandleForReading.readDataToEndOfFile() }
            let windows = await read { () -> [Data] in
                guard let duration, let pcm else { return [] }
                return AudioSampling.extract(from: pcm.fileHandleForReading, duration: duration)
            }
            let data = await report
            await withCheckedContinuation { continuation in
                exited.notify(queue: .global(qos: .utility)) { continuation.resume() }
            }
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else {
                trace?.failed(.decode, failure: .decoding, metrics: [.code: Int(process.terminationStatus)])
                throw AudioDecodingError.unreadable
            }
            return Output(gain: Self.gain(from: String(decoding: data, as: UTF8.self)), windows: windows)
        } onCancel: { self.cancel() }
    }

    static func gain(from report: String) -> Double? {
        guard let summary = report.range(of: "Integrated loudness:", options: .backwards) else { return nil }
        let fields = report[summary.upperBound...].split(whereSeparator: \.isWhitespace)
        func value(_ key: String) -> Double? {
            guard let index = fields.firstIndex(of: Substring(key)), index + 1 < fields.count else { return nil }
            return Double(fields[index + 1])
        }
        guard let integrated = value("I:"), integrated.isFinite, let peak = value("Peak:") else { return nil }
        // BS.1770 absolute gate. Leave silence alone and reserve 1 dB of true peak headroom.
        if integrated <= -70 || peak == -.infinity { return 1 }
        guard peak.isFinite else { return nil }
        return pow(10, min(-14 - integrated, -1 - peak) / 20)
    }
}
