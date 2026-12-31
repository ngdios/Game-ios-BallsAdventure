import Foundation
import GameKit

/// Deterministic generator for all levels. The same level number always produces the same level.
/// Port of Kotlin `game/LevelGenerator.kt`: every Rng call happens in the same order (Swift, like Kotlin,
/// evaluates arguments left to right and short-circuits && / ||), Float maths keep the Kotlin order.
enum LevelGenerator {
    static let MAX_LEVEL = 3000
    static let EASY_LEVELS = 10

    enum Mech: CaseIterable {
        /// JUMPPAD is Android 1.1 only: it sits between SLOPE and BOOSTER there, so the 1.1 random sequence
        /// is reproduced, and it is left out of the 1.0 levels (`features: false`).
        case SLOPE, JUMPPAD, BOOSTER, HALFPIPE, NARROW, GAP, TILT, HOLES, MOVING,
             CONVEYOR, MALLET, SWEEPER, PUSHER, SPLIT, BARRELS, COLLAPSE, BOUNCE

        var intro: Int {
            switch self {
            case .SLOPE: return 3
            case .JUMPPAD: return 4
            case .BOOSTER: return 5
            case .HALFPIPE: return 7
            case .NARROW: return 11
            case .GAP: return 13
            case .TILT: return 15
            case .HOLES: return 17
            case .MOVING: return 19
            case .CONVEYOR: return 21
            case .MALLET: return 23
            case .SWEEPER: return 25
            case .PUSHER: return 27
            case .SPLIT: return 29
            case .BARRELS: return 32
            case .COLLAPSE: return 35
            case .BOUNCE: return 38
            }
        }
    }

    fileprivate static let HAZARDS: [Mech] = [.NARROW, .GAP, .TILT, .HOLES, .MOVING, .CONVEYOR, .MALLET,
                                              .SWEEPER, .PUSHER, .SPLIT, .BARRELS, .COLLAPSE, .BOUNCE]

    @inline(__always)
    fileprivate static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    static func difficulty(_ n: Int) -> Float {
        if n <= EASY_LEVELS { return 0 }
        let base: Float
        if n <= 30 { base = lerp(0.06, 0.26, Float(n - 11) / 19) }
        else if n <= 100 { base = lerp(0.26, 0.5, Float(n - 30) / 70) }
        else { base = 0.5 + 0.42 * (1 - Kt.exp(Float(-(n - 100)) / 900)) }
        let saw: Float
        switch n % 10 {
        case 0: saw = 0.1
        case 1: saw = -0.08
        case 2: saw = -0.04
        default: saw = 0
        }
        return (base + saw).coerceIn(0.03, 0.95)
    }

    /// Android 1.1: eight worlds of 100 levels each, repeating (1.0 had the first four).
    static let WORLDS = 8
    static func palette(_ n: Int) -> Int { ((n - 1) / 100) % WORLDS }
    /// Android 1.0 palette rule, kept for the 1.0 parity tests.
    static func classicPalette(_ n: Int) -> Int { ((n - 1) / 100) % 4 }

    /// The level as played (Android 1.1). `features: false` gives the Android 1.0 layout the golden tests pin down.
    static func generate(_ n: Int, features: Bool = true) -> Level {
        Gen(n.coerceIn(1, MAX_LEVEL), v11: features).run(features: features)
    }
}

private final class Gen {
    typealias Mech = LevelGenerator.Mech

    let n: Int
    let rng: Rng
    let d: Float
    let easy: Bool
    let speed: Float
    let baseW: Float
    let track = Track()
    var pieces: [Piece] = []
    var coins: [Coin] = []
    let available: [Mech]
    /// Mechanics introduced in this level or just before get extra exposure.
    let featured: [Mech]
    let target: Float

    init(_ n: Int, v11: Bool) {
        // Same initialisation order as the Kotlin property initialisers (target may draw from rng).
        self.n = n
        rng = Rng(Int64(n) * 7919 + 104729)
        d = LevelGenerator.difficulty(n)
        easy = n <= LevelGenerator.EASY_LEVELS
        speed = easy ? 6.0 + Float(n - 1) * 0.08 : LevelGenerator.lerp(6.6, 10.6, d)
        baseW = easy ? 4.0 : LevelGenerator.lerp(3.7, 2.3, d)
        let mechs = Mech.allCases.filter { v11 || $0 != .JUMPPAD }
        available = mechs.filter { $0.intro <= n }
        featured = mechs.filter { n >= $0.intro && n < $0.intro + 2 }
        target = easy ? 150 + Float(n) * 6 : LevelGenerator.lerp(230, 560, d) + rng.range(-20, 20)
    }

    @inline(__always) private func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    func ease(_ m: Mech) -> Float { n < m.intro + 4 ? Kt.min(d, 0.1) : d }

    @discardableResult
    func add(_ len: Float, _ turn: Float = 0, _ dy: Float = 0, _ linear: Bool = false, _ make: (Float, Float) -> Piece) -> Piece {
        let s0 = track.length
        track.extend(len, turn, dy, linear)
        let p = make(s0, track.length)
        pieces.append(p)
        return p
    }

    func chooseTurn(_ max: Float) -> Float {
        let yaw = track.endYaw
        let mag = rng.range(max * 0.35, max)
        let sign: Float
        if yaw > 0.55 { sign = -1 } else if yaw < -0.55 { sign = 1 } else { sign = rng.sign() }
        return sign * mag
    }

    func chooseDy(_ max: Float) -> Float {
        let y = track.endY
        let mag = rng.range(max * 0.4, max)
        var dy: Float
        if y > 8 { dy = -mag } else if y < 3.5 { dy = mag } else { dy = rng.sign() * mag }
        if y + dy < 3 || y + dy > 9.5 { dy = -dy }
        return dy
    }

    func railsFor() -> Bool {
        if easy { return true }
        if n <= 20 { return rng.chance(lerp(0.7, 0.25, Float(n - 11) / 9)) }
        return rng.chance(0.08)
    }

    func coinRow(_ p: Piece, _ s0: Float, _ count: Int, _ u: Float, _ wave: Float = 0, _ spacing: Float = 1.7) {
        for i in 0..<Swift.max(count, 0) {
            let s = s0 + Float(i) * spacing
            if s > p.s1 - 0.5 { break }
            let uu = u + wave * Kt.sin(Float(i) * 0.9)
            let off = p.surface(s, uu, 0)
            if off.isNaN { continue }
            coins.append(Coin(s, uu, track.y(s) + off + Phys.R + 0.1))
        }
    }

    func plainCoins(_ p: Piece, _ w: Float) {
        if !rng.chance(easy ? 0.85 : 0.6) { return }
        let lim = Kt.max(0, w * 0.5 - 0.7)
        let u = easy ? rng.range(-0.6, 0.6) : rng.range(-lim, lim)
        let count = Swift.min(7, Kt.toInt((p.len - 2) / 1.7))
        if count >= 3 { coinRow(p, p.s0 + 1.5, count, u, rng.chance(0.4) ? Kt.min(lim, 0.9) : 0) }
    }

    func plain(_ curvy: Bool) {
        let w = baseW + rng.range(-0.15, 0.25)
        let len = rng.range(10, 22)
        let turn = curvy ? chooseTurn(easy ? 1.1 : lerp(1.0, 1.5, d)) : 0
        let dy = available.contains(.SLOPE) && rng.chance(0.4) ? chooseDy(lerp(1.2, 2.4, d)) : 0
        let rails = railsFor() || (abs(turn) > 1.1 && rng.chance(0.4))
        let p = add(len, turn, dy) { a, b in PlainPiece(a, b, w, rails) }
        plainCoins(p, w)
    }

    func hazard(_ m: Mech) {
        let e = ease(m)
        switch m {
        case .SLOPE:
            plain(rng.chance(0.5))
        case .BOOSTER:
            let w = baseW
            let p = add(rng.range(12, 16), 0, rng.chance(0.3) ? chooseDy(1) : 0) { a, b in BoosterPiece(a, b, w, self.railsFor()) }
            coinRow(p, (p as! BoosterPiece).padS1 + 1, 5, 0, 0, 2.2)
        case .JUMPPAD:
            // Android 1.1: a pad on a straight deck throws the ball up; the coins trace its flight
            let w = baseW
            let len = Phys.flightDistance(speed * 1.3, JumpPadPiece.LAUNCH_VY, 0) + 4.4 + 3
            let p = add(len, 0, 0) { a, b in JumpPadPiece(a, b, w, self.railsFor()) } as! JumpPadPiece
            let y0 = track.y(p.padS0)
            let reach = Phys.flightDistance(speed, JumpPadPiece.LAUNCH_VY, 0)
            var x: Float = 0.6
            while x < reach - 0.6 {
                let t = x / speed
                coins.append(Coin(p.padS0 + x, 0, JumpPadPiece.LAUNCH_VY * t + y0 - 0.5 * Phys.G * t * t + Phys.R + 0.15))
                x += 1.3
            }
        case .HALFPIPE:
            let w: Float = 4.4
            let p = add(rng.range(14, 22), chooseTurn(0.9), 0) { a, b in HalfPipePiece(a, b, w, 1.6) }
            for i in 0..<8 {
                let s = p.s0 + 2 + Float(i) * 1.6
                if s > p.s1 - 1 { break }
                let u = 1.5 * Kt.sin(Float(i) * 0.8)
                coins.append(Coin(s, u, track.y(s) + p.surface(s, u, 0) + Phys.R + 0.1))
            }
        case .NARROW:
            let w = lerp(2.0, 1.2, e)
            let len = lerp(8, 18, e)
            let turn = e > 0.35 && rng.chance(0.5) ? chooseTurn(0.6) : 0
            let p = add(len, turn, 0) { a, b in NarrowPiece(a, b, w) }
            coinRow(p, p.s0 + 1.5, 8, 0)
        case .GAP:
            lead(4)
            let rampLen: Float = 4
            let rise = rampLen * Phys.RAMP_SLOPE
            let drop: Float = track.endY > 5.5 ? rng.range(0.4, 1.4) : (track.endY > 4 ? rng.range(0, 0.6) : 0)
            let v = speed
            let vy = v * Phys.RAMP_SLOPE
            let dist = Phys.flightDistance(v, vy, drop + 0)
            let gap = Kt.max(1.4, dist * lerp(0.32, 0.62, e))
            let landLen: Float = 5
            let w = Kt.max(baseW, 2.8)
            let s0 = track.length
            track.extend(rampLen, 0, rise, true)
            let launchY = track.endY
            track.extend(gap, 0, -drop, true)
            track.extend(landLen, 0, 0)
            let p = GapPiece(s0, track.length, w, rampLen, gap)
            pieces.append(p)
            // arc of coins following the jump
            var x: Float = 0.6
            while x < gap {
                let t = x / v
                coins.append(Coin(p.launchS + x, 0, launchY + vy * t - 0.5 * Phys.G * t * t + Phys.R + 0.15))
                x += 1.2
            }
        case .BOUNCE:
            lead(3)
            let v = speed
            let dist = Phys.flightDistance(v, Phys.BOUNCE_VY, 0)
            let gap = Kt.max(1.6, dist * lerp(0.36, 0.6, e))
            let padLen: Float = 1.2
            let w = Kt.max(baseW, 2.8)
            let total = 1.5 + padLen + 0.8 + gap + 5
            let p = add(total, 0, 0) { a, b in BouncePiece(a, b, w, padLen, gap) } as! BouncePiece
            let y0 = track.y(p.padS1)
            var x: Float = 0.5
            while x < gap + 0.8 {
                let t = x / v
                coins.append(Coin(p.padS1 + x, 0, y0 + Phys.BOUNCE_VY * t - 0.5 * Phys.G * t * t + Phys.R + 0.15))
                x += 1.1
            }
        case .TILT:
            lead(2)
            let w = Kt.max(baseW, 2.6)
            let p = add(lerp(8, 16, e), 0, 0) { a, b in
                TiltPiece(a, b, w, self.lerp(0.10, 0.28, e), self.lerp(3.8, 2.3, e), self.rng.range(0, 6.28))
            }
            coinRow(p, p.s0 + 1.5, 6, 0)
        case .HOLES:
            let w = Kt.max(baseW, 2.9)
            let len = lerp(10, 20, e)
            var holes: [[Float]] = []
            var s: Float = 3
            var side = rng.sign()
            let hs = lerp(0.6, 0.9, e)
            let hu = lerp(0.55, 0.85, e)
            while s < len - 2 {
                let free = 2 * Phys.R + lerp(0.9, 0.45, e)
                var hu2 = hu
                var lo = -w * 0.5 + free + hu2
                var hi = w * 0.5 - hu2
                if lo > hi { hu2 = (w - free) * 0.5 - 0.02; lo = -w * 0.5 + free + hu2; hi = w * 0.5 - hu2 }
                let c = side * rng.range(Kt.min(lo, hi), hi)
                holes.append([s, c, hs, hu2])
                side = -side
                s += rng.range(lerp(3.6, 2.6, e), lerp(4.6, 3.4, e))
            }
            let p = add(len, 0, 0) { a, b in
                HolesPiece(a, b, w, holes.map { [$0[0] + a, $0[1], $0[2], $0[3]] })
            }
            coinRow(p, p.s0 + 1, 10, 0, w * 0.25, 1.5)
        case .MOVING:
            lead(2)
            let w = Kt.max(baseW, 2.8)
            let platW = lerp(2.2, 1.45, e)
            let amp = Kt.min(lerp(0.6, 1.3, e), w * 0.5)
            let p = add(lerp(8, 14, e), 0, 0) { a, b in
                MovingPiece(a, b, w, platW, amp, self.lerp(4.2, 2.6, e), self.rng.range(0, 6.28))
            }
            coinRow(p, p.s0 + 2, 5, 0, 0, 2)
        case .CONVEYOR:
            let w = Kt.max(baseW, 2.6)
            let dir = rng.sign()
            let p = add(lerp(7, 14, e), 0, 0) { a, b in ConveyorPiece(a, b, w, dir, self.lerp(3, 7.5, e)) }
            coinRow(p, p.s0 + 1.5, 6, -dir * (w * 0.5 - 0.6))
        case .MALLET:
            let count = e < 0.3 ? 1 : 1 + rng.int(e > 0.6 ? 3 : 2)
            let w = Kt.max(baseW, 2.8)
            let period = lerp(3.4, 2.1, e)
            var ph = rng.range(0, 6.28)
            for _ in 0..<count {
                let phNow = ph
                let p = add(7, 0, 0) { a, b in MalletPiece(a, b, w, 2.6, self.lerp(0.95, 1.15, e), period, phNow) } as! MalletPiece
                coins.append(Coin(p.pivotS, 0, track.y(p.pivotS) + Phys.R + 0.1))
                ph += rng.range(1.2, 2.4)
            }
        case .SWEEPER:
            let w = Kt.max(baseW, 3.2)
            let p = add(8, 0, 0) { a, b in SweeperPiece(a, b, w, self.rng.sign() * self.lerp(1.4, 2.5, e), self.rng.range(0, 6.28)) }
            coinRow(p, p.s0 + 1, 4, w * 0.3, 0, 2)
        case .PUSHER:
            let w = Kt.max(baseW, 2.8)
            let nb = 1 + rng.int(e > 0.5 ? 3 : 2)
            var side = rng.sign()
            var blocks: [[Float]] = []
            for i in 0..<nb { blocks.append([2.5 + Float(i) * 2.4, side, rng.range(0, 1)]); side = -side }
            let len = 3 + Float(nb) * 2.4
            let p = add(len, 0, 0) { a, b in
                PusherPiece(a, b, w, blocks.map { [$0[0] + a, $0[1], $0[2]] }, self.lerp(3.2, 1.9, e))
            }
            coinRow(p, p.s0 + 1, nb + 2, 0, 0, 2.4)
        case .SPLIT:
            let laneW = lerp(1.6, 1.2, e)
            let w = 2 * laneW + lerp(1.0, 1.6, e)
            let p = add(lerp(10, 18, e), 0, 0) { a, b in SplitPiece(a, b, w, laneW) } as! SplitPiece
            coinRow(p, p.e0 + 1, 6, rng.sign() * p.c)
        case .BARRELS:
            let w = Kt.max(baseW, 3.0)
            let lanes: [Float] = w > 3.4 && e > 0.5 ? [-w * 0.3, 0, w * 0.3] : [-w * 0.25, w * 0.25]
            let count = lanes.count + (e > 0.6 ? 1 : 0)
            let ls = (0..<count).map { lanes[$0 % lanes.count] }
            let len: Float = 16
            let p = add(len, 0, 0) { a, b in BarrelPiece(a, b, w, ls, self.lerp(3, 5.5, e), (len + 2) / Float(count) + 1.3) }
            coinRow(p, p.s0 + 1, 6, 0, 0, 2.4)
        case .COLLAPSE:
            let w = lerp(2.6, 1.6, e)
            let p = add(lerp(8, 16, e), 0, 0) { a, b in CollapsePiece(a, b, w) }
            coinRow(p, p.s0 + 1.5, 6, 0)
        }
    }

    /// Short safe straight so obstacles never start right after a curve.
    func lead(_ len: Float) {
        let last = pieces[pieces.count - 1]
        if last is PlainPiece && abs(track.curvature(track.length - 0.5)) < 0.02 { return }
        let w = baseW
        let easy = self.easy
        add(len, 0, 0) { a, b in PlainPiece(a, b, w, easy) }
    }

    private func pick(_ list: [Mech]) -> Mech? {
        let it = list.filter { available.contains($0) }
        return it.isEmpty ? nil : it[rng.int(it.count)]
    }

    func run(features: Bool) -> Level {
        track.start(0, 5, 0, 0)
        add(10) { a, b in StartPiece(a, b, 4.6) }
        let w0 = Kt.max(baseW, 3.4)
        add(easy ? 12 : 8) { a, b in PlainPiece(a, b, w0, true) }
        var lastHazard = false
        var checkpointPlaced = false
        let wantsCheckpoint = n > 30 && target > 300
        let hazards = LevelGenerator.HAZARDS.filter { available.contains($0) }
        let basics: [Mech] = [.SLOPE, .JUMPPAD, .BOOSTER, .HALFPIPE]
        while track.length < target {
            if wantsCheckpoint && !checkpointPlaced && track.length > target * 0.5 {
                let w = Kt.max(baseW, 3)
                add(6) { a, b in CheckpointPiece(a, b, w, true) }
                checkpointPlaced = true
                lastHazard = false
                continue
            }
            let rest = lastHazard && (easy || rng.chance(lerp(0.85, 0.35, d)))
            if rest || easy && !rng.chance(0.4) {
                plain(rng.chance(0.65))
                lastHazard = false
                continue
            }
            let m: Mech?
            if !featured.isEmpty && rng.chance(0.65) { m = featured[rng.int(featured.count)] }
            else if easy { m = pick(basics) }
            else if !hazards.isEmpty && rng.chance(0.4 + 0.45 * d) { m = hazards[rng.int(hazards.count)] }
            else { m = pick(basics) }
            guard let mech = m else { plain(rng.chance(0.6)); lastHazard = false; continue }
            hazard(mech)
            lastHazard = LevelGenerator.HAZARDS.contains(mech)
        }
        add(6) { a, b in PlainPiece(a, b, w0, true) }
        add(18) { a, b in FinishPiece(a, b, 4.6) }
        if !features {
            return Level(number: n, track: track, pieces: pieces, coins: coins, speed: speed, difficulty: d,
                         easy: easy, palette: LevelGenerator.classicPalette(n))
        }
        let pal = LevelGenerator.palette(n)
        let f = WorldFeatures.apply(n: n, track: track, pieces: pieces, coins: coins, speed: speed, d: d, palette: pal)
        return Level(number: n, track: track, pieces: f.pieces, coins: f.coins, speed: speed, difficulty: d,
                     easy: easy, palette: pal)
    }
}
