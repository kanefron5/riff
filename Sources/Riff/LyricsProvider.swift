import Foundation

struct DownloadedLyrics: Sendable {
    let text: String
    let source: String
    let url: String?

    var displayText: String {
        let body = text.replacingOccurrences(
            of: #"(?m)^(?:\[\d+:\d{2}(?:[.:]\d+)?\][ \t]*)+"#, with: "", options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return body + "\n\n────────\n" + source + (url.map { "\n" + $0 } ?? "")
    }
}

enum LyricsProvider {
    static let source = "LRCLIB"

    private struct Response: Decodable {
        let id: Int
        let instrumental: Bool
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    static func fetch(_ track: Track) async throws -> DownloadedLyrics? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !track.album.isEmpty && track.album != "Неизвестный альбом" {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration.isFinite && track.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(track.duration.rounded())))
        }
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Riff (macOS music player)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        return try decode(data, status: (response as? HTTPURLResponse)?.statusCode)
    }

    static func decode(_ data: Data, status: Int?) throws -> DownloadedLyrics? {
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let result = try JSONDecoder().decode(Response.self, from: data)
        guard !result.instrumental else { return nil }
        for case let text? in [result.syncedLyrics, result.plainLyrics] {
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return DownloadedLyrics(text: text, source: source, url: "https://lrclib.net/api/get/\(result.id)")
            }
        }
        return nil
    }
}
