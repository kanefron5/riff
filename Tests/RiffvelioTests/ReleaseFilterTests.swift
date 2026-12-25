import Foundation
import XCTest
@testable import RiffvelioDomain
@testable import HomeFeature

final class ReleaseFilterTests: XCTestCase {
    @MainActor
    func testDoraLibrarySinglesWithDifferentCreditsAndPunctuation() {
        let entries = [
            ("Папик", "дора, Yanix", "дора", "Синглы"),
            ("Барбисайз", "дора, МЭЙБИ БЭЙБИ", "МЭЙБИ БЭЙБИ", "Синглы"),
            ("Не исправлюсь", "дора, Мэйби Бэйби", "дора", "Синглы"),
            ("Пошлю его на...", "дора", "дора", "Синглы"),
            ("почему?", "дора", "дора", "Я НЕ КОММЕРЦИЯ")
        ]
        let tracks = entries.enumerated().map { index, entry in
            Track(id: String(index), sourceID: "test", path: "/test/\(index)", title: entry.0,
                  artist: entry.1, album: entry.3, albumArtist: entry.2, genre: "", year: 2020,
                  disc: 1, number: index, duration: 100, artwork: nil, added: .distantPast, liked: nil)
        }
        let catalog = Catalog(tracks)
        let feed = ReleaseFeed()
        feed.start(catalog: catalog, years: 10)
        defer { feed.stop() }
        for title in ["Папик", "Барбисайз", "Не исправлюсь", "Пошлю его на...", "Почему"] {
            let release = NewRelease(id: title, artist: "дора", title: title,
                                     date: "2020-07-14", type: "Single")
            XCTAssertTrue(release.exists(in: catalog), title)
            XCTAssertFalse(feed.isAvailable(release), title)
        }
    }

    @MainActor
    func testSinglesWithMultipleArtistsAreRecognized() {
        let tracks = ["Барбисайз", "Не исправлюсь"].enumerated().map { index, title in
            Track(id: String(index), sourceID: "test", path: "/test/\(index)", title: title,
                  artist: "дора, МЭЙБИ БЭЙБИ", album: "Синглы", albumArtist: "МЭЙБИ БЭЙБИ",
                  genre: "", year: 2026, disc: 1, number: index, duration: 100,
                  artwork: nil, added: .distantPast, liked: nil)
        }
        let catalog = Catalog(tracks)
        let feed = ReleaseFeed()
        feed.start(catalog: catalog, years: 1)
        defer { feed.stop() }
        let today = ISO8601DateFormatter().string(from: Date()).prefix(10)
        for track in tracks {
            for artist in ["Дора", "Мэйби Бэйби"] {
                let release = NewRelease(id: "test", artist: artist, title: track.title, date: String(today), type: "Single")
                XCTAssertTrue(release.exists(in: catalog))
                XCTAssertFalse(feed.isAvailable(release))
            }
        }
        let other = NewRelease(id: "other", artist: "Другой", title: tracks[0].title, date: String(today), type: "Single")
        XCTAssertFalse(other.exists(in: catalog))
    }

    func testRollingWindowsAndPartialDates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        XCTAssertTrue(ReleaseTimeWindow.month.includes("2026-11-22", now: now, calendar: calendar))
        XCTAssertFalse(ReleaseTimeWindow.month.includes("2026-11-21", now: now, calendar: calendar))
        XCTAssertTrue(ReleaseTimeWindow.year.includes("2026-01-01", now: now, calendar: calendar))
        XCTAssertFalse(ReleaseTimeWindow.year.includes("2025-12-21", now: now, calendar: calendar))
        XCTAssertFalse(ReleaseTimeWindow.year.includes("2027-01-01", now: now, calendar: calendar))
        XCTAssertTrue(ReleaseDate.includes("2026-06", since: now.addingTimeInterval(-365 * 86400), through: now, calendar: calendar))
        XCTAssertTrue(ReleaseTimeWindow.all.includes("2000"))
    }

    func testDepthAndKinds() {
        XCTAssertEqual(ReleaseSearchDepth.validated(0), 1)
        XCTAssertEqual(ReleaseSearchDepth.validated(10), 10)
        XCTAssertEqual(NewRelease(id: "1", artist: "A", title: "B", date: "2026", type: "Single").kind, .single)
        XCTAssertNil(NewRelease(id: "2", artist: "A", title: "B", date: "2026", type: "EP").kind)
    }
}
