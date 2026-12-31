import XCTest
import GameKit
@testable import BallsAdventure

/// Android 1.1 features: ball shop, daily rewards, star chests, hold/jump/roll-back controls and the four new worlds.
final class Version11Tests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "BallsAdventureTests.v11.\(UUID().uuidString)")!
    }

    private func repo() -> ProgressRepository { ProgressRepository(prefs: Prefs(name: "progress", defaults: defaults)) }

    // MARK: economy

    func testUnlockTableMatchesAndroid() {
        XCTAssertEqual(BallCatalog.unlockOrder, [0, 1, 2, 3, 7, 8, 9, 10, 13, 16, 22, 23, 30, 4, 6, 15, 17, 21, 24, 25,
                                                 5, 11, 14, 20, 28, 29, 31, 12, 18, 19, 26, 27])
        XCTAssertEqual(BallCatalog.unlockLevel[0], 0)
        XCTAssertEqual(BallCatalog.unlockLevel[1], 5)
        XCTAssertEqual(BallCatalog.unlockLevel[27], 2900)
        XCTAssertEqual([Rarity.COMMON.price, Rarity.RARE.price, Rarity.EPIC.price, Rarity.LEGENDARY.price], [250, 600, 1200, 2500])
    }

    func testBallsUnlockByClearingLevels() {
        let r = repo()
        XCTAssertFalse(r.state.isBallUnlocked(1))
        for n in 1...5 { r.completeLevel(n, 1, 0) }
        XCTAssertTrue(r.state.isBallUnlocked(1), "ball 1 unlocks once level 5 is cleared")
        XCTAssertFalse(r.state.isBallUnlocked(2))
        XCTAssertEqual(r.state.unlockedBallCount, 2)
    }

    func testBuyBallForOneDay() {
        let r = repo()
        let t0: Int64 = 1_800_000_000_000
        XCTAssertFalse(r.buyBall(12, nowMs: t0), "not enough coins")
        r.completeLevel(1, 3, 3000)
        XCTAssertTrue(r.buyBall(12, nowMs: t0))
        XCTAssertEqual(r.state.coins, 3000 - BallCatalog[12].rarity.price)
        XCTAssertFalse(r.state.isBallUnlocked(12))
        XCTAssertTrue(r.state.isBallUsable(12, t0 + 1000))
        r.selectBall(12, nowMs: t0 + 1000)
        XCTAssertEqual(r.state.selectedBall, 12)
        // survives a restart
        let again = repo()
        XCTAssertEqual(again.state.rentalLeft(12, t0 + 3_600_000), Progress.RENTAL_MS - 3_600_000)
        XCTAssertEqual(again.state.selectedBall, 12)
        // after 24 hours it locks again and the default ball comes back
        again.expireRentals(nowMs: t0 + Progress.RENTAL_MS + 1)
        XCTAssertFalse(again.state.isBallUsable(12, t0 + Progress.RENTAL_MS + 1))
        XCTAssertEqual(again.state.selectedBall, 0)
        XCTAssertTrue(again.state.ballRentals.isEmpty)
        // owned balls cannot be bought
        XCTAssertFalse(again.buyBall(0, nowMs: t0))
    }

    func testRentalFromTheFutureIsIgnored() {
        let r = repo()
        r.rentBall(3, nowMs: 1_000_000_000)
        XCTAssertEqual(r.state.rentalLeft(3, 1_000_000_000 - 10_000_000), 0, "clock moved back: not valid")
    }

    func testDailyRewardStreak() {
        let r = repo()
        let d: Int64 = 20_000
        XCTAssertEqual(r.state.dailyDay(d), 1)
        var got: [Int] = []
        for i in 0..<8 { got.append(r.claimDaily(today: d + Int64(i))) }
        XCTAssertEqual(got, [50, 75, 100, 150, 200, 300, 500, 50])
        XCTAssertEqual(r.claimDaily(today: d + 7), 0, "only once a day")
        XCTAssertEqual(r.state.dailyDay(d + 8), 2)
        // missing a day restarts the streak
        XCTAssertEqual(r.claimDaily(today: d + 10), 50)
        XCTAssertEqual(r.state.dailyStreak, 1)
        XCTAssertEqual(repo().state.lastDailyDay, d + 10)
    }

    func testStarChests() {
        let r = repo()
        XCTAssertEqual(Progress.chestReward(0), 1000)
        XCTAssertEqual(Progress.chestReward(5), 2250)
        XCTAssertEqual(Progress.chestReward(12), 3000)
        for n in 1...59 { r.completeLevel(n, 3, 0) }
        XCTAssertEqual(r.state.chapterStars(0), 177)
        XCTAssertFalse(r.state.canOpenChest(0))
        XCTAssertEqual(r.openChest(0), 0)
        r.completeLevel(60, 3, 0)
        XCTAssertTrue(r.state.canOpenChest(0))
        let before = r.state.coins
        XCTAssertEqual(r.openChest(0), 1000)
        XCTAssertEqual(r.state.coins, before + 1000)
        XCTAssertEqual(r.openChest(0), 0, "a chest opens once")
        XCTAssertEqual(repo().state.openedChests, [0])
    }

    // MARK: controls

    private final class Listener: WorldListener {
        var jumps = 0
        func onStart() {}
        func onCoin(_ collected: Int, _ total: Int) {}
        func onJump() { jumps += 1 }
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

    private func world(_ n: Int = 1) -> (GameWorld, Listener) {
        let lis = Listener()
        let w = GameWorld(lis)
        w.setLevel(LevelGenerator.generate(n))
        w.prepare()
        return (w, lis)
    }

    private func run(_ w: GameWorld, _ seconds: Float) {
        var t: Float = 0
        while t < seconds { w.update(Float(1) / 60); t += Float(1) / 60 }
    }

    func testHoldToRollLetGoToStop() {
        let (w, _) = world()
        w.input.down(800, 0)
        run(w, 2)
        XCTAssertEqual(w.state, .PLAYING)
        XCTAssertGreaterThan(w.ball.vs, 4, "rolls while held")
        w.input.up()
        run(w, 1.5)
        XCTAssertLessThan(abs(w.ball.vs), 0.05, "stops when let go")
        let s = w.ball.s
        run(w, 2)
        XCTAssertEqual(w.ball.s, s, accuracy: 0.05, "stays parked")
    }

    func testPullDownRollsBack() {
        let (w, _) = world()
        w.input.down(800, 0)
        run(w, 2)
        // pull straight down past 7% of the screen height
        w.input.move(0, 200, y: 1000, ms: 2000, dyFromStart: 200)
        run(w, 1.5)
        XCTAssertLessThan(w.ball.vs, -1, "rolls backwards")
        XCTAssertTrue(w.rollingBack)
    }

    func testSwipeUpJumps() {
        let (w, lis) = world()
        w.input.down(800, 0)
        run(w, 1)
        var ms: Double = 1000
        for k in 1...4 { ms += 16; w.input.move(0, -20, y: 800 - Float(k) * 20, ms: ms, dyFromStart: -Float(k) * 20) }
        w.update(Float(1) / 60)
        w.update(Float(1) / 60)
        XCTAssertEqual(lis.jumps, 1)
        XCTAssertFalse(w.ball.grounded)
        XCTAssertGreaterThan(w.ball.vy, 4)
    }

    /// Swipes up from y 700 on a phone-sized screen; returns the finger's y and the time after the swipe.
    private func phoneSwipeUp(_ w: GameWorld, _ ms: inout Double) -> Float {
        var y: Float = 700
        for _ in 1...5 { ms += 16; y -= 16; w.input.move(0, -16, y: y, ms: ms, dyFromStart: y - 700) }
        return y
    }

    func testFingerReturningAfterJumpKeepsRolling() {
        // bug: the finger sliding back down after a swipe-up counted as "pull down", so the ball
        // braked and rolled backwards on landing
        let (w, lis) = world()
        w.input.screenW = 390; w.input.screenH = 844
        var ms: Double = 0
        w.input.down(700, ms)
        run(w, 2)
        var y = phoneSwipeUp(w, &ms)
        for _ in 1...8 { ms += 20; y += 10; w.input.move(0, 10, y: y, ms: ms, dyFromStart: y - 700); w.update(Float(1) / 60) }
        XCTAssertEqual(lis.jumps, 1)
        run(w, 2.5)
        XCTAssertTrue(w.ball.grounded, "landed")
        XCTAssertFalse(w.rollingBack)
        XCTAssertGreaterThan(w.ball.vs, 5.5, "still rolling at full speed after landing")
    }

    func testPullDownAfterJumpStillRollsBack() {
        let (w, _) = world()
        w.input.screenW = 390; w.input.screenH = 844
        var ms: Double = 0
        w.input.down(700, ms)
        run(w, 2)
        var y = phoneSwipeUp(w, &ms)
        run(w, 0.3)
        // back to the start (80) and then a further 80 below it
        for _ in 1...16 { ms += 20; y += 10; w.input.move(0, 10, y: y, ms: ms, dyFromStart: y - 700); w.update(Float(1) / 60) }
        run(w, 2.5)
        XCTAssertTrue(w.rollingBack)
        XCTAssertLessThan(w.ball.vs, -1, "a real pull-down still rolls back")
    }

    func testSlowSwipeDoesNotJump() {
        let (w, lis) = world()
        w.input.down(800, 0)
        run(w, 1)
        // the same rise spread over a second is a steer, not a swipe
        var ms: Double = 1000
        for k in 1...10 { ms += 120; w.input.move(0, -8, y: 800 - Float(k) * 8, ms: ms, dyFromStart: -Float(k) * 8) }
        run(w, 0.2)
        XCTAssertEqual(lis.jumps, 0)
    }

    func testBallSpeedSetting() {
        let (slow, _) = world()
        slow.ballSpeed = 0.75
        let (fast, _) = world()
        fast.ballSpeed = 1.25
        slow.input.down(800, 0); fast.input.down(800, 0)
        run(slow, 3); run(fast, 3)
        XCTAssertGreaterThan(fast.ball.s, slow.ball.s + 3)
    }

    /// Tutorial levels are cleared by just holding the screen.
    func testEasyLevelsWinByHolding() {
        for n in 1...10 {
            let (w, _) = world(n)
            w.input.down(800, 0)
            var t: Float = 0
            while t < 240 && w.state != .WON && w.state != .FAILED { w.update(Float(1) / 60); t += Float(1) / 60 }
            XCTAssertEqual(w.state, .WON, "level \(n) (t=\(t), s=\(w.ball.s))")
        }
    }

    // MARK: worlds

    func testFeaturesKeepTheTrack() {
        for n in [1, 4, 37, 401, 555, 650, 777, 1234, 2999] {
            let a = LevelGenerator.generate(n, features: false)
            let b = LevelGenerator.generate(n)
            XCTAssertEqual(a.track.length, b.track.length, "level \(n)")
            XCTAssertEqual(a.pieces.count, b.pieces.count, "level \(n)")
            for (p, q) in zip(a.pieces, b.pieces) {
                XCTAssertEqual(p.s0, q.s0); XCTAssertEqual(p.s1, q.s1)
            }
            XCTAssertGreaterThanOrEqual(b.coins.count, 5)
        }
    }

    func testEightWorldsWithSignatureObstacles() {
        XCTAssertEqual(Palette.all.map(\.name).suffix(4), ["Snowy Peaks", "Desert Oasis", "Lantern Night", "Candy Land"])
        let kinds: [Int: (Piece) -> Bool] = [4: { $0 is IcePiece }, 5: { $0 is DunePiece }, 6: { $0 is LanternPiece }, 7: { $0 is GumdropPiece }]
        for (pal, isSig) in kinds {
            var with = 0
            let levels = Array(stride(from: pal * 100 + 1, through: pal * 100 + 100, by: 3))
            for n in levels {
                let l = LevelGenerator.generate(n)
                XCTAssertEqual(l.palette, pal)
                if l.pieces.contains(where: isSig) { with += 1 }
                for (q, isOther) in kinds where q != pal { XCTAssertFalse(l.pieces.contains(where: isOther), "level \(n)") }
            }
            XCTAssertGreaterThan(Float(with) / Float(levels.count), 0.9, "world \(pal + 1)")
        }
        XCTAssertFalse(LevelGenerator.generate(150).pieces.contains { $0 is IcePiece || $0 is DunePiece || $0 is LanternPiece || $0 is GumdropPiece })
    }

    func testJumpPadsFromLevelFour() {
        for n in 1...3 { XCTAssertFalse(LevelGenerator.generate(n).pieces.contains { $0 is JumpPadPiece }) }
        XCTAssertTrue(LevelGenerator.generate(4).pieces.contains { $0 is JumpPadPiece }, "level 4 introduces the jump pad")
        let withPads = (4...200).filter { n in LevelGenerator.generate(n).pieces.contains { $0 is JumpPadPiece } }.count
        XCTAssertGreaterThan(withPads, 60, "a basic piece, as common as the booster")
        for n in [4, 50, 300] {
            XCTAssertFalse(LevelGenerator.generate(n, features: false).pieces.contains { $0 is JumpPadPiece }, "1.0 levels unchanged")
        }
    }

    func testJumpPadThrowsTheBallUpAndItLandsOnTheDeck() {
        // every pad in the first 400 levels: rolling over it at level speed launches the ball, which comes down on track
        var checked = 0
        for n in 4...400 {
            let l = LevelGenerator.generate(n)
            for case let pad as JumpPadPiece in l.pieces {
                let (w, lis) = world(n)
                w.input.down(800, 0)
                run(w, 0.2)
                w.ball.s = pad.padS0 - 2; w.ball.u = 0; w.ball.vs = l.speed; w.ball.vy = 0; w.ball.grounded = true
                w.ball.y = l.track.y(w.ball.s) + Phys.R
                var launched = false, landed = false
                var t: Float = 0
                while t < 4 && w.state == .PLAYING && !landed {
                    let wasGrounded = w.ball.grounded
                    w.update(Float(1) / 60); t += Float(1) / 60
                    if wasGrounded && !w.ball.grounded && w.ball.vy > 5 { launched = true }
                    if launched && w.ball.grounded { landed = true }
                }
                XCTAssertTrue(launched, "level \(n) pad at \(pad.padS0) did not launch")
                XCTAssertTrue(landed && w.state == .PLAYING, "level \(n) pad at \(pad.padS0): ball did not land safely (\(w.state))")
                XCTAssertEqual(lis.jumps, 0, "the pad is not a player jump")
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 100)
    }

    func testGumdropsLeaveALane() {
        for n in stride(from: 701, through: 800, by: 1) {
            let l = LevelGenerator.generate(n)
            for case let g as GumdropPiece in l.pieces {
                for d in g.drops {
                    let left = (d[1] - d[2]) + g.width / 2
                    let right = g.width / 2 - (d[1] + d[2])
                    XCTAssertGreaterThanOrEqual(Kt.max(left, right), 2 * Phys.R + 0.3, "level \(n)")
                }
            }
        }
    }

    func testLanternBridgeGoesDark() {
        guard let (n, lp) = (601...700).lazy.compactMap({ n -> (Int, LanternPiece)? in
            (LevelGenerator.generate(n).pieces.first { $0 is LanternPiece } as? LanternPiece).map { (n, $0) }
        }).first else { return XCTFail("no lantern bridge") }
        let lis = Listener()
        let w = GameWorld(lis)
        let level = LevelGenerator.generate(n)
        w.setLevel(level)
        w.prepare()
        let bridge = level.pieces.first { $0.s0 == lp.s0 } as! LanternPiece
        // hold until on the bridge, then stop: the dark catches up and the planks drop
        w.input.down(800, 0)
        var t: Float = 0
        while t < 240 && w.ball.s < bridge.s0 + 1.5 && (w.state == .PLAYING || w.state == .READY) {
            w.update(Float(1) / 60); t += Float(1) / 60
        }
        XCTAssertEqual(w.state, .PLAYING)
        w.input.up()
        t = 0
        while t < 30 && w.state == .PLAYING { w.update(Float(1) / 60); t += Float(1) / 60 }
        XCTAssertNotEqual(w.state, .PLAYING, "level \(n): standing still on a lantern bridge must drop you")
    }

    /// Every swapped piece's coins sit on its deck (or over the pad's arc), never inside a gumdrop.
    func testCoinsOnFeaturePieces() {
        for n in [5, 9, 420, 520, 620, 720, 2777] {
            let l = LevelGenerator.generate(n)
            for c in l.coins {
                guard let p = l.pieces.first(where: { c.s >= $0.s0 && c.s < $0.s1 }) else { continue }
                if let g = p as? GumdropPiece {
                    for d in g.drops {
                        let ds = c.s - d[0], du = c.u - d[1]
                        XCTAssertGreaterThan(ds * ds + du * du, d[2] * d[2], "level \(n) coin in a gumdrop")
                    }
                }
                if let dn = p as? DunePiece {
                    XCTAssertEqual(c.y, l.track.y(c.s) + dn.height(c.s) + Phys.R + 0.1, accuracy: 0.01, "level \(n) dune coin")
                }
            }
        }
    }
}
