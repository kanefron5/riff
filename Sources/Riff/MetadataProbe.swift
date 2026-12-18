import Foundation

extension Metadata {
    private struct ProbeResult: Decodable {
        struct Stream: Decodable {
            let index: Int
            let codec_type: String?
            let duration: String?
            let tags: [String: String]?
            let disposition: [String: Int]?
            var isPicture: Bool { disposition?["attached_pic"] == 1 }
        }

        struct Format: Decodable {
            let duration: String?
            let tags: [String: String]?
        }

        let streams: [Stream]
        let format: Format
    }

    /// Keep blocking pipe reads off Swift's cooperative executor.
    static func probe(_ url: URL, cache: URL) async throws -> AudioTags {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try readProbe(url, cache: cache) })
            }
        }
    }

    private static func readProbe(_ url: URL, cache: URL) throws -> AudioTags {
        let tags = "title,artist,album,genre,track,tracknumber,disc,discnumber,album_artist,albumartist,album artist,date,year"
        let entries = "stream=codec_type,index,duration:stream_disposition=attached_pic:stream_tags=\(tags):format=duration:format_tags=\(tags)"
        let data = try output("ffprobe", ["-show_entries", entries, "-of", "json", "-i", url.path], limit: 1024 * 1024)
        let result = try JSONDecoder().decode(ProbeResult.self, from: data)
        guard let audio = result.streams.first(where: { $0.codec_type == "audio" }),
              !result.streams.contains(where: { $0.codec_type == "video" && !$0.isPicture }) else { throw Failure.noAudio }
        let seconds = result.format.duration.flatMap(Double.init) ?? audio.duration.flatMap(Double.init) ?? 0
        var fields: [String: String] = [:]
        // Ogg stores tags on the audio stream. Other containers put them on the file.
        for group in [result.format.tags, audio.tags] {
            for (key, value) in group ?? [:] {
                let name = key.lowercased()
                fields[(name == "albumartist" || name == "album artist") ? "album_artist" : name] = value
            }
        }
        var artwork: String?
        if let picture = result.streams.first(where: { $0.codec_type == "video" && $0.isPicture }),
           let image = try? output("ffmpeg", [
               "-nostdin", "-i", url.path, "-map", "0:\(picture.index)", "-frames:v", "1",
               "-c:v", "copy", "-f", "image2pipe", "pipe:1"
           ], limit: 32 * 1024 * 1024) {
            artwork = cacheArtwork(image, in: cache)
        }
        return try makeTags(url: url, fields: fields, duration: seconds, artwork: artwork)
    }

    private static func output(_ tool: String, _ arguments: [String], limit: Int) throws -> Data {
        guard let executable = AudioTools.url(tool) else { throw Failure.unavailableTool }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = ["-v", "error", "-protocol_whitelist", "file,pipe"] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
        defer {
            timeout.cancel()
            try? pipe.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }
        var output = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            guard output.count + chunk.count <= limit else { throw Failure.unreadable }
            output.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unreadable }
        return output
    }
}
