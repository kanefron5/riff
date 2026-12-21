import XCTest
import RiffDomain
@testable import ProfileFeature

final class MusicProfileTests: XCTestCase {
    func testTimeAndTags() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 12 * 3600)
        let track = Track(id: "1", sourceID: "s", path: "a", title: "Song", artist: "A",
                          album: "", albumArtist: "", genre: "Rock, Pop; Rock", year: 0, disc: 1,
                          number: 1, duration: 200, artwork: nil, added: now, liked: nil)
        let events = [
            Listen(id: "1", trackID: "1", started: now, seconds: 100, repeated: false),
            Listen(id: "2", trackID: "missing", started: now.addingTimeInterval(-60), seconds: 20, repeated: false),
            Listen(id: "3", trackID: "1", started: now.addingTimeInterval(-7 * 86400), seconds: 150, repeated: true)
        ]
        let data = MusicProfile(history: events, catalog: Catalog([track]), days: 7, now: now, calendar: calendar)
        XCTAssertEqual(data.total, 120)
        XCTAssertEqual(data.tagged, 100)
        XCTAssertEqual(data.genres.map(\.seconds), [50, 50])
        XCTAssertEqual(data.peak, 12)
        XCTAssertEqual(data.periods[2].first?.id, "A")
        XCTAssertEqual(data.hours[11], 20)
        XCTAssertEqual(data.tracks.map(\.id), ["1"])
    }
}
