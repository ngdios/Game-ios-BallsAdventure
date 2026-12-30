import XCTest
@testable import BallsAdventure

/// Auto-run: once the level starts the ball keeps rolling forward without the finger held down.
final class AutoRunTests: XCTestCase {
    private final class Listener: WorldListener {
        var fails = 0
        func onStart() {}
        func onCoin(_ collected: Int, _ total: Int) {}
        func onJump() {}
        func onLand(_ strength: Float) {}
        func onBoost() {}
        func onHit(_ strength: Float) {}
        func onSwing() {}
        func onSplash() {}
        func onCheckpoint() {}
        func onWin(_ stars: Int, _ coins: Int) {}
        func onFail() { fails += 1 }
        func onRespawn() {}
        func onRolling(_ speed: Float, _ grounded: Bool) {}
    }

    private func world(_ n: Int = 1) -> (GameWorld, Listener) {
        let lis = Listener()
        let w = GameWorld(lis)
        w.autoRun = true
        w.setLevel(LevelGenerator.generate(n))
        w.prepare()
        return (w, lis)
    }

    private func run(_ w: GameWorld, _ seconds: Float) {
        var t: Float = 0
        while t < seconds { w.update(Float(1) / 60); t += Float(1) / 60 }
    }

    func testWaitsForTheFirstTouch() {
        let (w, _) = world()
        run(w, 2)
        XCTAssertEqual(w.state, .READY)
        XCTAssertEqual(w.ball.vs, 0, accuracy: 1e-6, "does not roll before the player starts")
    }

    func testKeepsRollingAfterLettingGo() {
        let (w, _) = world()
        w.input.down(800, 0)
        run(w, 0.1)
        w.input.up()
        run(w, 2)
        XCTAssertEqual(w.state, .PLAYING)
        XCTAssertGreaterThan(w.ball.vs, 4, "rolls on its own after a tap")
        let s = w.ball.s
        run(w, 1)
        XCTAssertGreaterThan(w.ball.s, s + 3, "keeps moving forward")
    }

    func testPullDownStillRollsBackThenResumes() {
        let (w, _) = world()
        w.input.down(800, 0)
        run(w, 2)
        w.input.move(0, 200, y: 1000, ms: 2000, dyFromStart: 200)
        run(w, 1.5)
        XCTAssertTrue(w.rollingBack)
        XCTAssertLessThan(w.ball.vs, -1, "pull down still rolls back")
        w.input.up()
        run(w, 1.5)
        XCTAssertFalse(w.rollingBack)
        XCTAssertGreaterThan(w.ball.vs, 4, "rolls forward again after letting go")
    }

    /// The straight first level is finished by auto-run alone, with no input after the first tap.
    func testFirstLevelFinishesHandsFree() {
        let (w, lis) = world(1)
        w.input.down(800, 0)
        run(w, 0.1)
        w.input.up()
        var t: Float = 0
        while t < 120 && w.state == .PLAYING { w.update(Float(1) / 60); t += Float(1) / 60 }
        XCTAssertEqual(lis.fails, 0, "never falls off")
        XCTAssertEqual(w.state, .WON)
    }
}
