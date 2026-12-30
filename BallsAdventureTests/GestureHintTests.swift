import XCTest
@testable import BallsAdventure

/// Ready-screen gesture hints: the 1.1 cycle order, captions and the jump / roll-back dot paths.
final class GestureHintTests: XCTestCase {
    func testCycleOrderAndCaptions() {
        XCTAssertEqual(GestureHint.STEER.next, .JUMP)
        XCTAssertEqual(GestureHint.JUMP.next, .BACK)
        XCTAssertEqual(GestureHint.BACK.next, .STEER)
        XCTAssertEqual(GestureHint.STEER.caption, "DRAG LEFT / RIGHT TO STEER")
        XCTAssertEqual(GestureHint.JUMP.caption, "SWIPE UP TO JUMP")
        XCTAssertEqual(GestureHint.BACK.caption, "PULL DOWN TO ROLL BACK")
        XCTAssertEqual(GestureHint.cycleSeconds, 3.0)
    }

    func testJumpDotRisesAndFades() {
        let start = GestureHint.flickDot(jump: true, t: 0.0, index: 0)
        XCTAssertEqual(start.y, 30, accuracy: 1e-9)
        XCTAssertEqual(start.alpha, 0, accuracy: 1e-9)
        let top = GestureHint.flickDot(jump: true, t: 0.4, index: 0)
        XCTAssertEqual(top.y, -30, accuracy: 1e-9)
        XCTAssertEqual(top.alpha, 1, accuracy: 1e-9)
        XCTAssertEqual(GestureHint.flickDot(jump: true, t: 0.8, index: 0).alpha, 0, accuracy: 1e-9)
        // Trail dots lag the lead dot.
        XCTAssertEqual(GestureHint.flickDot(jump: true, t: 0.02, index: 1).alpha, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(GestureHint.flickDot(jump: true, t: 0.2, index: 2).y,
                             GestureHint.flickDot(jump: true, t: 0.2, index: 0).y)
    }

    /// The hint starts below the ball on every iPhone height and still fits above the home indicator.
    func testPlacementClearsTheBall() {
        // (screen height, bottom safe area): SE, mini/13 Pro, Pro Max
        for (h, bottom) in [(CGFloat(667), CGFloat(0)), (812, 34), (844, 34), (932, 34)] {
            let p = GestureHint.placement(screenH: h, safeBottom: bottom)
            XCTAssertGreaterThan(p.top, h * 0.724, "hint must start below the ball on \(h)")
            XCTAssertLessThanOrEqual(p.top + GestureHint.naturalHeight * p.scale, h - bottom, "fits on \(h)")
            XCTAssertGreaterThanOrEqual(p.scale, 0.7)
        }
    }

    func testBackDotSlidesDown() {
        XCTAssertEqual(GestureHint.flickDot(jump: false, t: 0.1, index: 0).y, -28, accuracy: 1e-9)
        XCTAssertEqual(GestureHint.flickDot(jump: false, t: 0.6, index: 0).y, 28, accuracy: 1e-9)
        XCTAssertEqual(GestureHint.flickDot(jump: false, t: 0.6, index: 0).alpha, 1, accuracy: 1e-9)
        XCTAssertEqual(GestureHint.flickDot(jump: false, t: 0.95, index: 0).alpha, 0, accuracy: 1e-9)
    }
}
