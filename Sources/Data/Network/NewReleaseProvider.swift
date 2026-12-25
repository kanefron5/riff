import RiffvelioDiagnostics
import Foundation
import RiffvelioDomain

package actor NewReleaseProvider {
    package static let shared = NewReleaseProvider()
    private struct Response: Decodable {
        let count: Int?
        let `release-groups`: [Group]?
    }
    private struct Group: Decodable {
        let id: String
        let title: String
        let `primary-type`: String?
        let `first-release-date`: String?
        let `artist-credit`: [Credit]?
    }
    private struct Credit: Decodable { let name: String? }
    private struct Entry: Codable {
        let date: Date
        let releases: [NewRelease]
        let years: Int?
    }
    private var nextRequest = Date()
    private let defaults = UserDefaults.standard
    private let session: URLSession

    package init(session: URLSession = .shared) {
        self.session = session
    }

    package static let refreshInterval: TimeInterval = 24 * 60 * 60

    package struct Cached: Sendable {
        package let date: Date
        package let releases: [NewRelease]
        package let years: Int
    }

    private func entry(for artist: String) -> Entry? {
        let key = "newReleases.mb.v3." + NewRelease.normalized(artist)
        guard let data = defaults.data(forKey: key) else { return nil }
        let trace = Diagnostics.shared.begin(.releases)
        do { return try trace.run(.cacheRead) { try JSONDecoder().decode(Entry.self, from: data) } }
        catch { return nil }
    }

    package func cached(artists: [String]) -> [String: Cached] {
        var result = [String: Cached]()
        for artist in artists {
            if let entry = entry(for: artist) {
                result[artist] = Cached(date: entry.date, releases: entry.releases, years: entry.years ?? 1)
            }
        }
        return result
    }

    package func fetch(
        artists: [String],
        years: Int,
        success: @Sendable (String, Cached) async -> Void,
        failure: @Sendable (String, String) async -> Void
    ) async {
        var consecutiveFailures = 0
        for artist in artists {
            if Task.isCancelled { break }
            let previous = entry(for: artist)
            if let previous, (previous.years ?? 1) >= years,
               Date().timeIntervalSince(previous.date) < Self.refreshInterval {
                consecutiveFailures = 0
                await success(artist, Cached(date: previous.date, releases: previous.releases, years: previous.years ?? 1))
                continue
            }
            do {
                let found = try await request(artist, years: years)
                Diagnostics.shared.log(.debug, .releasesLoaded, metrics: [.count: found.count])
                try Task.checkCancellation()
                // Keep discoveries even after they leave the search window.
                var byID = Dictionary((previous?.releases ?? []).map { ($0.id, $0) },
                                      uniquingKeysWith: { first, _ in first })
                for release in found { byID[release.id] = release }
                let updated = Entry(date: Date(), releases: Array(byID.values), years: years)
                let key = "newReleases.mb.v3." + NewRelease.normalized(artist)
                let cacheTrace = Diagnostics.shared.begin(.releases)
                do {
                    let data = try cacheTrace.run(.cacheWrite) { try JSONEncoder().encode(updated) }
                    defaults.set(data, forKey: key)
                } catch {
                    // The fetched releases remain available for this session.
                }
                consecutiveFailures = 0
                await success(artist, Cached(date: updated.date, releases: updated.releases, years: years))
            } catch {
                if Task.isCancelled { break }
                Diagnostics.shared.log(.warning, .releasesFailed, failure: .classify(error))
                await failure(artist, error.localizedDescription)
                consecutiveFailures += 1
                if consecutiveFailures >= 3 { break }
            }
        }
    }

    private func request(_ artist: String, years: Int) async throws -> [NewRelease] {
        let trace = Diagnostics.shared.begin(.releases)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let cutoff = Calendar.current.date(byAdding: .year, value: -years, to: Date()) ?? Date()
        let minimum = formatter.string(from: cutoff)
        let maximum = formatter.string(from: Date())
        let escaped = artist.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        var groups = [Group]()
        var offset = 0
        while true {
            try Task.checkCancellation()
            var url = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/")!
            url.queryItems = [
                .init(name: "query", value: "artist:\"\(escaped)\" AND (primarytype:album OR primarytype:single) AND firstreleasedate:[\(minimum) TO \(maximum)]"),
                .init(name: "fmt", value: "json"), .init(name: "limit", value: "100"),
                .init(name: "offset", value: String(offset))
            ]
            guard let endpoint = url.url else { throw URLError(.badURL) }
            var request = URLRequest(url: endpoint, timeoutInterval: 15)
            request.setValue("Riffvelio/6.0.0 (https://musicbrainz.org/doc/MusicBrainz_API)", forHTTPHeaderField: "User-Agent")
            let data = try await send(request, trace: trace)
            let response = try trace.run(.decode) { try JSONDecoder().decode(Response.self, from: data) }
            guard let page = response.`release-groups`, !page.isEmpty else { break }
            groups += page
            offset += page.count
            if let count = response.count, offset >= count { break }
            if response.count == nil && page.count < 100 { break }
        }
        return groups.compactMap { group -> NewRelease? in
            guard let date = group.`first-release-date`, date >= minimum, date <= maximum,
                  let type = group.`primary-type`, ["Album", "Single"].contains(type),
                  let credit = group.`artist-credit`?.first?.name,
                  NewRelease.normalized(credit) == NewRelease.normalized(artist) else { return nil }
            return NewRelease(id: group.id, artist: credit, title: group.title, date: date, type: type)
        }
    }

    private func send(_ request: URLRequest, trace: DiagnosticTrace) async throws -> Data {
        for attempt in 0..<3 {
            let slot = max(Date(), nextRequest)
            nextRequest = slot.addingTimeInterval(1.1)
            let delay = slot.timeIntervalSinceNow
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            try Task.checkCancellation()
            let (data, response) = try await Diagnostics.shared.request(request, session: session, service: .releases, trace: trace)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return data }
            if (status == 503 || status == 429), attempt < 2 {
                trace.note(.request, metrics: [.attempt: attempt + 1, .code: status])
                try await Task.sleep(for: .seconds(2 * (attempt + 1)))
                continue
            }
            trace.failed(.response, failure: status == 0 ? .invalidResponse : .http, metrics: [.code: status, .attempt: attempt + 1])
            throw CatalogHTTPError(status: status)
        }
        throw CatalogHTTPError(status: 503)
    }

    private struct CatalogHTTPError: LocalizedError {
        let status: Int
        var errorDescription: String? { "HTTP \(status)" }
    }

}
