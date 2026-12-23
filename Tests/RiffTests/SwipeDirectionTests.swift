import XCTest
import RiffUI

final class SwipeDirectionTests: XCTestCase {
    func testHorizontalMovementLocksAndKeepsReversals() {
        var direction = SwipeDirection()
        XCTAssertEqual(direction.move(x: 5, y: 1).0, .pending)
        let result = direction.move(x: 8, y: 1)
        XCTAssertEqual(result.0, .horizontal)
        XCTAssertEqual(result.1, 13)
        let reverse = direction.move(x: -4, y: 20)
        XCTAssertEqual(reverse.0, .horizontal)
        XCTAssertEqual(reverse.1, -4)
    }

    func testVerticalAndDiagonalScrollingCannotBecomeSwipe() {
        var vertical = SwipeDirection()
        XCTAssertEqual(vertical.move(x: 2, y: 7).0, .vertical)
        XCTAssertEqual(vertical.move(x: 40, y: 0).0, .vertical)

        var diagonal = SwipeDirection()
        XCTAssertEqual(diagonal.move(x: 8, y: 7).0, .vertical)
        XCTAssertEqual(diagonal.move(x: 30, y: 0).0, .vertical)
    }
}
