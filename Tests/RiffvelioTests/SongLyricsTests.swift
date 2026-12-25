import XCTest
@testable import RiffvelioDomain

final class SongLyricsTests: XCTestCase {
    func testPlaybackAndBackwardSeek() {
        let song = SongLyrics("[00:02.30] First\r\n[00:04.500]\r\n[01:00] Last")
        XCTAssertNil(song.index(at: 2.29))
        XCTAssertEqual(song.index(at: 2.3), 0)
        XCTAssertEqual(song.index(at: 4.5), 1)
        XCTAssertEqual(song.lines[1].text, "")
        XCTAssertEqual(song.index(at: 61), 2)
        XCTAssertEqual(song.index(at: 3), 0)
    }

    func testLongTimelineWithDuplicateTimesAndSeeks() {
        let song = SongLyrics((0..<1000).map { "[\($0):00] Line" }.joined(separator: "\n") + "\n[500:00] Second")
        XCTAssertEqual(song.index(at: 59940), 1000)
        XCTAssertEqual(song.index(at: 30000), 501)
        XCTAssertEqual(song.index(at: 29999.9), 499)
        XCTAssertNil(SongLyrics("Plain").index(at: 0))
    }

    func testRepeatedLinesAndOffset() {
        let song = SongLyrics("[ar:Artist]\n[00:01.5][00:12.50] Repeat\n[00:03:25] Other\n[offset:+250]")
        XCTAssertEqual(song.lines.map(\.start), [1.25, 3, 12.25])
        XCTAssertEqual(song.lines.map(\.text), ["Repeat", "Other", "Repeat"])
    }

    func testPlainAndMixedTextStayReadable() {
        for text in ["[Verse]\nFirst\nSecond", "[00:02] First\nSecond", "[00:99] Invalid"] {
            let lyrics = SongLyrics(text)
            XCTAssertTrue(lyrics.lines.isEmpty)
            XCTAssertEqual(lyrics.text, text)
        }
    }
}
