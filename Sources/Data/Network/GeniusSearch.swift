import RiffvelioDiagnostics
import Foundation
import RiffvelioDomain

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
        let trace = Diagnostics.shared.begin(.lyricSearch)
        var url = URLComponents(string: "https://genius.com/api/search/lyric")!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let address = url.url else { throw URLError(.badURL) }
        var request = URLRequest(url: address, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await Diagnostics.shared.request(request, service: .lyricSearch, trace: trace)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            trace.failed(.response, failure: status == nil ? .invalidResponse : .http, metrics: [.code: status ?? 0])
            throw URLError(.badServerResponse)
        }
        return try trace.run(.decode) {
            try JSONDecoder().decode(Response.self, from: data).response.sections.flatMap(\.hits).map {
                LyricSearchHit(title: $0.result.title, artist: $0.result.primary_artist.name)
            }
        }
    }
}
