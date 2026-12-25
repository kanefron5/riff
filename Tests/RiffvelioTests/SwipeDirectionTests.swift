import AppKit
import XCTest
import RiffvelioUI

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

extension SwipeDirectionTests {
    func testInteractiveBackRequiresForwardProgress() {
        XCTAssertFalse(InteractiveBackPolicy.shouldCommit(distance: 40, width: 800))
        XCTAssertFalse(InteractiveBackPolicy.shouldCommit(distance: -200, width: 800))
        XCTAssertTrue(InteractiveBackPolicy.shouldCommit(distance: 160, width: 800))
        XCTAssertTrue(InteractiveBackPolicy.shouldCommit(distance: 105, width: 300))
        XCTAssertFalse(InteractiveBackPolicy.shouldCommit(distance: 10, width: 0))
    }
}

extension SwipeDirectionTests {
    func testHorizontalScrollAndTracksTakePrecedenceOverBack() {
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: false, overHorizontalScroll: false), .navigation)
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: false, overHorizontalScroll: true), .horizontalScroll)
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: true, overHorizontalScroll: false), .track)
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: true, overHorizontalScroll: true), .track)
    }
}

extension SwipeDirectionTests {
    func testBackOnlyStartsTowardTheRight() {
        XCTAssertFalse(InteractiveBackPolicy.canStart(distance: -20))
        XCTAssertFalse(InteractiveBackPolicy.canStart(distance: 0))
        XCTAssertTrue(InteractiveBackPolicy.canStart(distance: 20))
    }
}

extension SwipeDirectionTests {
    func testBackIsAvailableAtLeadingScrollBoundary() {
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: false, overHorizontalScroll: true,
                                              canScrollToLeading: false), .navigation)
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: false, overHorizontalScroll: true,
                                              canScrollToLeading: true), .horizontalScroll)
        XCTAssertEqual(SwipeOwnership.resolve(overTrack: true, overHorizontalScroll: true,
                                              canScrollToLeading: false), .track)
    }
}

extension SwipeDirectionTests {
    func testNativeScrollCancellationClearsMovement() throws {
        let source = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                           wheelCount: 2, wheel1: 9, wheel2: 15, wheel3: 0))
        source.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        let event = try XCTUnwrap(NSEvent(cgEvent: source))
        let cancelled = try XCTUnwrap(cancelledScrollEvent(from: event))
        XCTAssertTrue(cancelled.phase.contains(.cancelled))
        XCTAssertTrue(cancelled.momentumPhase.isEmpty)
        XCTAssertEqual(cancelled.scrollingDeltaX, 0)
        XCTAssertEqual(cancelled.scrollingDeltaY, 0)
    }
}

extension SwipeDirectionTests {
    @MainActor
    func testScrollPriorityUsesOnlyTheHitView() {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 80))
        scroll.documentView = document
        scroll.contentView.scroll(to: NSPoint(x: 100, y: 0))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(horizontalScrollAncestor(of: document) ?? -1, 100, accuracy: 1)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let free = NSView(frame: NSRect(x: 220, y: 0, width: 180, height: 100))
        root.addSubview(scroll)
        root.addSubview(free)
        XCTAssertEqual(horizontalScrollAt(pointInWindow: NSPoint(x: 50, y: 50), in: root) ?? -1, 100, accuracy: 1)
        XCTAssertNil(horizontalScrollAt(pointInWindow: NSPoint(x: 300, y: 50), in: root))
        XCTAssertNil(horizontalScrollAncestor(of: nil))
    }
}
