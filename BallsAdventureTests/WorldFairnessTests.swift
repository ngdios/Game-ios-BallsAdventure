import XCTest
import GameKit
@testable import BallsAdventure

/// The 1.1 obstacles must not make levels harder to finish for a simple autopilot than the plain 1.0 layout.
final class WorldFairnessTests: XCTestCase {
    private final class L: WorldListener {
        func onStart() {}; func onCoin(_ c: Int, _ t: Int) {}; func onJump() {}; func onLand(_ s: Float) {}
        func onBoost() {}; func onHit(_ s: Float) {}; func onSwing() {}; func onSplash() {}; func onCheckpoint() {}
        func onWin(_ s: Int, _ c: Int) {}; func onFail() {}; func onRespawn() {}; func onRolling(_ s: Float, _ g: Bool) {}
    }
    private func target(_ w: GameWorld) -> Float {
        let l = w.level!, b = w.ball
        if let g = l.pieceAt(b.s + 2) as? GumdropPiece {
            for d in g.drops where d[0] - 4 < b.s && b.s < d[0] + d[2] + 0.4 {
                return d[1] > 0 ? (-g.width * 0.5 + (d[1] - d[2])) * 0.5 : ((d[1] + d[2]) + g.width * 0.5) * 0.5
            }
        }
        return Golden.autoTarget(w)
    }
    /// returns (won, failedPieceType)
    private func play(_ n: Int, _ features: Bool) -> (Bool, String) {
        let w = GameWorld(L())
        w.input.screenW = 1080; w.input.screenH = 2400
        w.setLevel(LevelGenerator.generate(n, features: features))
        w.prepare()
        w.input.down(1200, 0)
        var t: Float = 0
        while t < 200 && w.state != .WON && w.state != .FAILED {
            if w.level != nil { w.input.move(((target(w) - w.ball.u) * 45).coerceIn(-60, 60), 0) }
            w.update(1 / 60); t += 1 / 60
        }
        if w.state == .WON { return (true, "") }
        return (false, "\(type(of: w.level!.pieceAt(w.ball.s)))@\(Int(w.ball.s))/\(Int(w.level!.track.length)) st=\(w.state)")
    }
    func testNewObstaclesKeepLevelsBeatable() {
        var out = ""
        for world in 0..<8 {
            var a = 0, b = 0, cnt = 0
            var fails: [String: Int] = [:]
            for n in stride(from: world * 100 + 3, through: world * 100 + 100, by: 4) {
                cnt += 1
                if play(n, false).0 { a += 1 }
                let r = play(n, true)
                if r.0 { b += 1 } else {
                    fails[String(r.1.split(separator: "@")[0]), default: 0] += 1
                    out += "level \(n) lost: \(r.1)\n"
                }
            }
            out += "world \(world + 1): base \(a)/\(cnt)  v11 \(b)/\(cnt)  fails \(fails)\n"
            XCTAssertGreaterThanOrEqual(b, a, "world \(world + 1) is harder with the 1.1 obstacles")
        }
        print(out)
    }
}
