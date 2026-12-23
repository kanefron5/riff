import Foundation
import RiffDomain

package enum GeniusSearch {
    private struct Response: Decodable {
        struct Hit: Decodable {
            struct Result: Decodable {
                let title: String
                let primary_artist: Artist
                struct Artist: Decodable { let name: String }
            }
            let result: Result
        }
        struct Section: Decodable { let hits: [Hit] }
        let response: Body
        struct Body: Decodable { let sections: [Section] }
    }

    package static func search(_ query: String) async throws -> [LyricSearchHit] {
        var url = URLComponents(string: "https://genius.com/api/search/lyric")!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let address = url.url else { throw URLError(.badURL) }
        var request = URLRequest(url: address, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Response.self, from: data).response.sections.flatMap(\.hits).map {
            LyricSearchHit(title: $0.result.title, artist: $0.result.primary_artist.name)
        }
    }
}
