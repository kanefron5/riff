import Foundation
import XCTest
@testable import RiffDomain

final class ReleaseFilterTests: XCTestCase {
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
