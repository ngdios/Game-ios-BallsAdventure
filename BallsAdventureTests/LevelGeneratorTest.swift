import XCTest
import GameKit
@testable import BallsAdventure

/// 1:1 port of the Android JUnit suite `LevelGeneratorTest.kt`.
/// (Hot loops use `if !cond { XCTFail }` instead of millions of XCTAssert calls.)
final class LevelGeneratorTest: XCTestCase {

    func testGenerationIsDeterministic() {
        for n in [1, 17, 250, 2999] {
            let a = LevelGenerator.generate(n)
            let b = LevelGenerator.generate(n)
            XCTAssertEqual(a.pieces.count, b.pieces.count)
            XCTAssertEqual(a.track.length, b.track.length, accuracy: 0.0001)
            XCTAssertEqual(a.coins.count, b.coins.count)
        }
    }

    func testAllLevelsAreFair() {
        var failures = 0
        func check(_ ok: Bool, _ msg: @autoclosure () -> String) {
            if !ok { failures += 1; if failures <= 20 { XCTFail(msg()) } }
        }
        for n in 1...LevelGenerator.MAX_LEVEL {
            let l = LevelGenerator.generate(n)
            let tr = l.track
            check(tr.length > 120, "level \(n) too short")
            check(l.pieces.last is FinishPiece, "level \(n) must end with finish")
            check(l.coins.count >= 5, "level \(n) has few coins: \(l.coins.count)")
            var s: Float = 0
            while s < tr.length {
                if !(abs(tr.yaw(s)) < 2.0) { check(false, "level \(n) yaw out of range at \(s)") }
                let y = tr.y(s)
                if !(y >= 1.5 && y <= 12) { check(false, "level \(n) height out of range at \(s): \(y)") }
                s += 1
            }
            for p in l.pieces {
                if let p = p as? GapPiece {
                    let launchY = tr.y(p.launchS)
                    let landY = tr.y(p.landS)
                    let reach = Phys.flightDistance(l.speed, l.speed * Phys.RAMP_SLOPE, launchY - landY)
                    check(p.gapLen <= reach * 0.8, "level \(n) gap \(p.gapLen) vs reach \(reach)")
                } else if let p = p as? BouncePiece {
                    let reach = Phys.flightDistance(l.speed, Phys.BOUNCE_VY, 0)
                    check(p.gapLen + 0.8 <= reach * 0.85, "level \(n) bounce gap \(p.gapLen) vs reach \(reach)")
                } else if let p = p as? HolesPiece {
                    for h in p.holes {
                        let left = (h[1] - h[3]) - (-p.width / 2)
                        let right = p.width / 2 - (h[1] + h[3])
                        check(Kt.max(left, right) >= 2 * Phys.R + 0.3, "level \(n) hole leaves no lane")
                    }
                }
            }
            if l.easy {
                for p in l.pieces {
                    let ok = p is StartPiece || p is FinishPiece || p is HalfPipePiece || (p is PlainPiece && p.rails) || (p is BoosterPiece && p.rails)
                    check(ok, "easy level \(n) has \(type(of: p))")
                }
            }
            // the track must never cross over itself
            let step: Float = 2
            var ps: [Float] = [], xs: [Float] = [], zs: [Float] = []
            s = 0
            while s <= tr.length { ps.append(s); xs.append(tr.x(s)); zs.append(tr.z(s)); s += step }
            var crossed = false
            for i in ps.indices where !crossed {
                var j = i + 1
                while j < ps.count {
                    if ps[j] - ps[i] >= 30 {
                        let dx = xs[i] - xs[j]; let dz = zs[i] - zs[j]
                        if !(Kt.sqrt(dx * dx + dz * dz) > 6) { crossed = true; break }
                    }
                    j += 1
                }
            }
            check(!crossed, "level \(n) self-intersects")
        }
        XCTAssertEqual(failures, 0)
    }

    func testDifficultyRisesAfterTheEasyLevels() {
        for n in 1...10 { XCTAssertEqual(LevelGenerator.difficulty(n), 0) }
        XCTAssertTrue(LevelGenerator.difficulty(50) > LevelGenerator.difficulty(12))
        XCTAssertTrue(LevelGenerator.difficulty(1500) > LevelGenerator.difficulty(150))
        XCTAssertTrue(LevelGenerator.difficulty(3000) <= 0.95)
    }

    private final class NoListener: WorldListener {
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
        func onFail() {}
        func onRespawn() {}
        func onRolling(_ speed: Float, _ grounded: Bool) {}
    }

    /// The first ten levels must be winnable even without touching the screen (Android 1.0 controls, where the
    /// ball always rolls; the 1.1 hold-to-roll version is `Version11Tests.testEasyLevelsWinByHolding`).
    func testEasyLevelsWinWithoutInput() {
        for n in 1...10 {
            let w = GameWorld(NoListener())
            w.classicControls = true
            w.setLevel(LevelGenerator.generate(n, features: false))
            w.prepare()
            w.input.down(); w.input.up()
            var t: Float = 0
            while t < 240 && w.state != .WON && w.state != .FAILED { w.update(Float(1) / 60); t += Float(1) / 60 }
            XCTAssertEqual(w.state, .WON, "level \(n) (t=\(t), s=\(w.ball.s))")
        }
    }
}
