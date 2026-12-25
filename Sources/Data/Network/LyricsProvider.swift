import RiffvelioDiagnostics
import RiffvelioLocalization
import Foundation
import RiffvelioDomain

package enum LyricsProvider {
    package static let source = "LRCLIB"

    private struct Response: Decodable {
        let id: Int
        let instrumental: Bool
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    package static func fetch(_ track: Track) async throws -> DownloadedLyrics? {
        let trace = Diagnostics.shared.begin(.lyrics)
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !track.album.isEmpty && track.album != MetadataPlaceholder.album {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration.isFinite && track.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(track.duration.rounded())))
        }
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Riffvelio (macOS music player)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await Diagnostics.shared.request(request, service: .lyrics, trace: trace)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 || status == 404 else {
            trace.failed(.response, failure: status == nil ? .invalidResponse : .http, metrics: [.code: status ?? 0])
            throw URLError(.badServerResponse)
        }
        return try trace.run(.decode) { try decode(data, status: status) }
    }

    package static func decode(_ data: Data, status: Int?) throws -> DownloadedLyrics? {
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
