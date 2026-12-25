import RiffvelioLocalization
import RiffvelioDiagnostics
import Foundation

package enum AudioTools {
    package static func url(_ name: String) -> URL? {
        let local = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
        return [local, URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
            .map { $0.appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    package static func version(of tool: String) -> String? {
        guard ["ffmpeg", "ffprobe"].contains(tool), let executable = url(tool) else { return nil }
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["-version"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let line = String(data: data, encoding: .utf8)?.split(separator: "\n").first else { return nil }
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count >= 3, words[0] == tool, words[1] == "version" else { return nil }
            return String(words[2])
        } catch {
            return nil
        }
    }
}

package enum AudioDecodingError: LocalizedError, DiagnosticClassifiedError {
    case missing, noDecoder, unreadable

    package var diagnosticFailure: DiagnosticFailure {
        switch self {
        case .missing: return .unavailable
        case .noDecoder: return .unavailable
        case .unreadable: return .decoding
        }
    }

    package var errorDescription: String? {
        switch self {
        case .missing: return L("file.unavailable.check.the.drive")
        case .noDecoder: return L("ffmpeg.is.required.for.this")
        case .unreadable: return L("could.not.decode.audio.check")
        }
    }
}
