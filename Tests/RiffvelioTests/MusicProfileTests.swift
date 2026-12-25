import XCTest
import RiffvelioDomain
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

extension MusicProfileTests {
    func testSoundGroupsUseVectorsAndKeepListeningTime() async throws {
        var rock = Array(repeating: Float.zero, count: 1280)
        rock[0] = 1
        var other = rock
        other[0] = 0
        other[1] = 1
        let result = try await SoundProfile.analyze(
            time: ["a": 120, "b": 60, "c": 80, "missing": 130, "invalid": 120],
            vectors: ["a": rock, "b": rock, "c": other, "invalid": [1]])
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.groups.map(\.seconds), [180, 80])
        XCTAssertEqual(Set(result.groups[0].ids), ["a", "b"])
        XCTAssertEqual(result.groups[1].ids, ["c"])
    }

    func testNoUsableVectors() async throws {
        let result = try await SoundProfile.analyze(time: ["a": 100], vectors: ["a": Array(repeating: 0, count: 1280)])
        XCTAssertTrue(result.groups.isEmpty)
    }
}

extension MusicProfileTests {
    func testPlaybackCheckpointsKeepAnalysisAndUpdateDurations() {
        let catalog = UUID()
        func input(_ time: [String: Double]) -> SoundProfile.Input {
            SoundProfile.Input(time: time, indexed: 3, catalog: catalog)
        }
        let initial = ["a": 30.0, "b": 10.0]
        let later = ["a": 42.0, "b": 10.0]
        XCTAssertEqual(input(initial), input(later))
        XCTAssertNotEqual(input(initial), input(["a": 42]))
        XCTAssertNotEqual(input(initial), input(["a": 30, "b": 10, "c": 2]))
        let group = SoundProfile.Group(seconds: 40, ids: ["a", "b"])
        XCTAssertEqual(group.duration(in: later), 52)
    }
}
