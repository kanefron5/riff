import XCTest
@testable import RiffvelioData

final class AudioSamplingTests: XCTestCase {
    func testCoverage() {
        let offsets = AudioSampling.offsets(duration: 180)
        XCTAssertEqual(offsets.count, 15)
        XCTAssertEqual(Set(offsets).count, 15)
        for (i, start) in offsets.prefix(5).enumerated() {
            XCTAssertEqual(start + AudioSampling.window / 2, Double(i * 36 + 18), accuracy: 0.001)
        }
        XCTAssertEqual(AudioSampling.offsets(duration: 1), [0])
        XCTAssertEqual(AudioSampling.offsets(duration: 8).count, 3)
    }

    func testSilence() {
        XCTAssertFalse(AudioSampling.audible([]))
        XCTAssertFalse(AudioSampling.audible([0, 0.0001, -0.0001]))
        XCTAssertTrue(AudioSampling.audible([0.01, -0.01]))
        XCTAssertNil(AudioSampling().result)
    }

    func testAdaptiveBudget() {
        var stable = AudioSampling()
        var changing = AudioSampling()
        var diverse = AudioSampling()
        for i in 0..<5 {
            stable.add([2, 0])
            changing.add(i == 0 ? [0, 1] : [1, 0])
            diverse.add(i.isMultiple(of: 2) ? [0, 1] : [1, 0])
        }
        XCTAssertEqual(stable.target, 5)
        XCTAssertEqual(stable.result, [1, 0])
        XCTAssertEqual(changing.target, 10)
        XCTAssertEqual(diverse.target, 15)
        for _ in 0..<5 { changing.add([0, 1]) }
        XCTAssertEqual(changing.target, 15)
    }
}
