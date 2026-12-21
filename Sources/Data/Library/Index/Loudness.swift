import AudioSupport
import Foundation
import RiffDomain

extension Library {
    package func loudnessEntries() throws -> [LoudnessEntry] {
        try db.query("""
            SELECT t.id, t.identity || ':' || t.signature, l.gain
            FROM current_tracks t LEFT JOIN loudness l
            ON l.track_id=t.id AND l.stamp=(t.identity || ':' || t.signature)
            """) { row in
            LoudnessEntry(id: row.text(0), stamp: row.text(1), gain: row.isNull(2) ? nil : row.real(2))
        }
    }

    package func measureLoudness(_ entry: LoudnessEntry, at url: URL) async throws -> Double? {
        guard let tool = AudioTools.url("ffmpeg") else { throw AudioDecodingError.noDecoder }
        let scan = LoudnessScan()
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .background).async {
                    continuation.resume(returning: scan.run(tool, url))
                }
            }
        } onCancel: { scan.cancel() }
        try Task.checkCancellation()
        guard let result else { return nil }
        // A rescan may have replaced the file while FFmpeg was reading it.
        return try db.query("""
            INSERT OR REPLACE INTO loudness(track_id,stamp,gain)
            SELECT id,?,? FROM current_tracks WHERE id=? AND (identity || ':' || signature)=?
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

    func run(_ tool: URL, _ url: URL) -> Double? {
        let pipe = Pipe()
        do {
            try lock.withLock {
                guard !cancelled else { throw CancellationError() }
                process.executableURL = tool
                process.qualityOfService = .background
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = pipe
                process.arguments = ["-nostdin", "-hide_banner", "-nostats", "-xerror",
                    "-threads", "1", "-filter_threads", "1",
                    "-protocol_whitelist", "file", "-i", url.path, "-map", "0:a:0",
                    "-af", "ebur128=peak=true:framelog=verbose", "-threads", "1", "-f", "null", "-"]
                try process.run()
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return Self.gain(from: String(decoding: data, as: UTF8.self))
        } catch { return nil }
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
