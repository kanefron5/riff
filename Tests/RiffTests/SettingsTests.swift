import XCTest
@testable import Riff

final class SettingsTests: XCTestCase {
    func testAnalysisTime() {
        let progress = AudioProgress(total: 4145, indexed: 958, failed: 7, offline: 180)
        XCTAssertEqual(progress.remaining, 3000)
        XCTAssertEqual(AudioProgress.estimate(tracks: progress.remaining, secondsPerTrack: 0.4), "около 20 мин")
        XCTAssertEqual(AudioProgress.estimate(tracks: 1), "меньше минуты")
        XCTAssertEqual(AudioProgress.estimate(tracks: 12000), "около 1 ч")
        XCTAssertEqual(AudioProgress.estimate(tracks: 4145), "около 21 мин")
    }

    func testSectionSearch() {
        let source = Source(id: "1", name: "Концерты", path: "/Volumes/USB", volumeID: "", relativePath: "",
                            automatic: false, lastScan: nil, online: false)
        func matches(_ text: String) -> [SettingsSection] {
            SettingsSection.allCases.filter { $0.matches(text, sources: [source]) }
        }
        XCTAssertEqual(matches("  "), SettingsSection.allCases)
        XCTAssertEqual(matches("РАДИО"), [.recommendations])
        XCTAssertEqual(matches("музыка  очередь"), [.recommendations])
        XCTAssertEqual(matches("индекс"), [.recommendations])
        XCTAssertEqual(matches("плавный переход"), [.playback])
        XCTAssertEqual(matches("концерты usb"), [.library])
        XCTAssertTrue(matches("несуществующий параметр").isEmpty)
    }
}
