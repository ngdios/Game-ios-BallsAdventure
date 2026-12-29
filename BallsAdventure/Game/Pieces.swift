import Foundation
import GameKit

// Port of Kotlin `game/Pieces.kt`: physics constants, the ball, and the 19 track piece classes.
// Class hierarchy, names and parameter order match Kotlin so `p is PlainPiece` style checks port 1:1
// (CheckpointPiece, BoosterPiece and NarrowPiece are PlainPiece subclasses, as on Android).

/// `PI.toFloat()` (Swift's `Float.pi` is rounded toward zero, Kotlin's is rounded to nearest).
private let PI_F = Float(Double.pi)

enum Phys {
    static let R: Float = 0.42
    static let G: Float = 13
    static let LAT_MAX: Float = 7.5
    static let RAMP_SLOPE: Float = 0.32
    static let BOUNCE_VY: Float = 7.2

    /// Horizontal distance a ball flies when launched at speed v with vertical speed vy and lands [drop] lower.
    static func flightDistance(_ v: Float, _ vy: Float, _ drop: Float) -> Float {
        let t = (vy + Kt.sqrt(vy * vy + 2 * G * Kt.max(drop, -vy * vy / (2 * G) + 0.001))) / G
        return v * t
    }
}

final class Ball {
    var s: Float = 0
    var u: Float = 0
    var y: Float = 0
    var vs: Float = 0
    var vCtrl: Float = 0
    var vPush: Float = 0
    var vy: Float = 0
    var grounded = true
    var boost: Float = 0
    var hitCooldown: Float = 0
    /// Rolling orientation quaternion (x, y, z, w).
    var q: [Float] = [0, 0, 0, 1]
    var wx: Float { pos[0] }
    var pos: [Float] = [0, 0, 0]

    func pushU(_ v: Float) { vPush = (vPush + v).coerceIn(-Phys.LAT_MAX * 1.6, Phys.LAT_MAX * 1.6) }
}

/// Events raised by pieces into the world.
protocol PieceEvents: AnyObject {
    func onBoost()
    func onBounce()
    func onHit(_ strength: Float)
    func onSwingNear()
}

/// Kotlin `abstract class Piece(val s0: Float, val s1: Float, val width: Float)`.
class Piece {
    let s0: Float
    let s1: Float
    let width: Float

    init(_ s0: Float, _ s1: Float, _ width: Float) {
        self.s0 = s0; self.s1 = s1; self.width = width
    }

    var len: Float { s1 - s0 }
    var rails: Bool { false }
    var hazard: Bool { false }
    /// Ball must not be slowed by braking here (ramps).
    func forceSpeed(_ s: Float) -> Bool { false }
    func halfWidth(_ s: Float) -> Float { width * 0.5 }
    /// Traction for steering and braking (1 = planks, lower = slippery ice). Android 1.1.
    var grip: Float { 1 }
    /// Slope of the deck surface along s on top of the track slope (dunes). Android 1.1.
    func deckSlope(_ s: Float) -> Float { 0 }

    /// Height offset of the deck above the centerline at (s, u), or NaN where there is no deck.
    func surface(_ s: Float, _ u: Float, _ t: Float) -> Float { abs(u) <= width * 0.5 ? 0 : .nan }

    /// Static plank spans across the track at s, written as (u0, u1) pairs. Returns floats written.
    func spans(_ s: Float, _ out: inout [Float]) -> Int { out[0] = -width * 0.5; out[1] = width * 0.5; return 2 }

    /// Whether the static deck/beams/posts exist at s.
    func hasDeck(_ s: Float) -> Bool { true }

    func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {}
    func reset() {}
}

final class StartPiece: Piece {
    override var rails: Bool { true }
}

class PlainPiece: Piece {
    private let hasRails: Bool
    init(_ s0: Float, _ s1: Float, _ width: Float, _ hasRails: Bool) {
        self.hasRails = hasRails
        super.init(s0, s1, width)
    }
    override var rails: Bool { hasRails }
}

final class CheckpointPiece: PlainPiece {
    override init(_ s0: Float, _ s1: Float, _ width: Float, _ rails: Bool) { super.init(s0, s1, width, rails) }
    var flagS: Float { s0 + 1.5 }
}

final class FinishPiece: Piece {
    override var rails: Bool { true }
    var gateS: Float { s0 + 3 }
}

/// Curved cross-section; the walls push the ball back to the middle.
final class HalfPipePiece: Piece {
    let flat: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ flat: Float) {
        self.flat = flat
        super.init(s0, s1, width)
    }
    var k: Float { let e = width * 0.5 - flat * 0.5; return 1.05 / (e * e) }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        let a = abs(u)
        if a > width * 0.5 { return .nan }
        let e = a - flat * 0.5
        return e > 0 ? k * e * e : 0
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if !ball.grounded { return }
        let a = abs(ball.u)
        let e = a - flat * 0.5
        if e > 0 { ball.pushU(-Kt.sign(ball.u) * Phys.G * 2 * k * e * 0.75 * dt) }
    }
}

final class BoosterPiece: PlainPiece {
    override init(_ s0: Float, _ s1: Float, _ width: Float, _ hasRails: Bool) { super.init(s0, s1, width, hasRails) }
    var padS0: Float { s0 + len * 0.3 }
    var padS1: Float { s0 + len * 0.3 + 2.4 }
    var padW: Float { Kt.min(width - 0.6, 1.8) }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if ball.grounded && padS0 <= ball.s && ball.s <= padS1 && abs(ball.u) < padW * 0.5 + 0.2 {
            if ball.boost < 1.0 { ev.onBoost() }
            ball.boost = 1.6
        }
    }
}

/// Ramp, gap, landing.
final class GapPiece: Piece {
    let rampLen: Float
    let gapLen: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ rampLen: Float, _ gapLen: Float) {
        self.rampLen = rampLen; self.gapLen = gapLen
        super.init(s0, s1, width)
    }
    var launchS: Float { s0 + rampLen }
    var landS: Float { s0 + rampLen + gapLen }
    override var hazard: Bool { true }
    override func forceSpeed(_ s: Float) -> Bool { s < landS }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        s > launchS && s < landS ? .nan : super.surface(s, u, t)
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        s > launchS - 0.05 && s < landS + 0.05 ? 0 : super.spans(s, &out)
    }
    override func hasDeck(_ s: Float) -> Bool { s <= launchS || s >= landS }
}

final class BouncePiece: Piece {
    let padLen: Float
    let gapLen: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ padLen: Float, _ gapLen: Float) {
        self.padLen = padLen; self.gapLen = gapLen
        super.init(s0, s1, width)
    }
    var padS0: Float { s0 + 1.5 }
    var padS1: Float { padS0 + padLen }
    var gapS0: Float { padS1 + 0.8 }
    var gapS1: Float { gapS0 + gapLen }
    override var hazard: Bool { true }
    override func forceSpeed(_ s: Float) -> Bool { s < gapS1 }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        s > gapS0 && s < gapS1 ? .nan : super.surface(s, u, t)
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        s > gapS0 - 0.05 && s < gapS1 + 0.05 ? 0 : super.spans(s, &out)
    }
    override func hasDeck(_ s: Float) -> Bool { s <= gapS0 || s >= gapS1 }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if ball.grounded && padS0 <= ball.s && ball.s <= padS1 {
            ball.grounded = false
            ball.vy = Phys.BOUNCE_VY
            ev.onBounce()
        }
    }
}

/// Deck that rocks left/right around the centerline.
final class TiltPiece: Piece {
    let maxAngle: Float
    let period: Float
    let phase: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ maxAngle: Float, _ period: Float, _ phase: Float) {
        self.maxAngle = maxAngle; self.period = period; self.phase = phase
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    func angle(_ t: Float) -> Float { maxAngle * Kt.sin(2 * PI_F * t / period + phase) }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        if abs(u) > width * 0.5 { return .nan }
        return u * Kt.tan(angle(t))
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int { 0 }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if ball.grounded { ball.pushU(-Phys.G * Kt.sin(angle(t)) * 0.85 * dt) }
    }
}

final class HolesPiece: Piece {
    /// each hole: [s, u, halfS, halfU]
    let holes: [[Float]]
    init(_ s0: Float, _ s1: Float, _ width: Float, _ holes: [[Float]]) {
        self.holes = holes
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        for h in holes where abs(s - h[0]) < h[2] && abs(u - h[1]) < h[3] { return .nan }
        return super.surface(s, u, t)
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        var u0 = -width * 0.5
        var n = 0
        // holes.filter { |s - h[0]| < h[2] }.sortedBy { h[1] } (stable, Float.compareTo order)
        let hs = KtSort.stableSortedBy(holes.filter { abs(s - $0[0]) < $0[2] }) { $0[1] }
        for h in hs {
            let a = h[1] - h[3]
            if a > u0 + 0.05 { out[n] = u0; out[n + 1] = a; n += 2 }
            u0 = Kt.max(u0, h[1] + h[3])
        }
        if width * 0.5 > u0 + 0.05 { out[n] = u0; out[n + 1] = width * 0.5; n += 2 }
        return n
    }
}

/// A long plank sliding left/right; the ball rides it.
final class MovingPiece: Piece {
    let platW: Float
    let amp: Float
    let period: Float
    let phase: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ platW: Float, _ amp: Float, _ period: Float, _ phase: Float) {
        self.platW = platW; self.amp = amp; self.period = period; self.phase = phase
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    var m0: Float { s0 + 1.2 }
    var m1: Float { s1 - 1.2 }
    func offset(_ t: Float) -> Float { amp * Kt.sin(2 * PI_F * t / period + phase) }
    private var lastOff: Float = .nan
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        if s < m0 || s > m1 { return super.surface(s, u, t) }
        return abs(u - offset(t)) <= platW * 0.5 ? 0 : .nan
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        s > m0 - 0.1 && s < m1 + 0.1 ? 0 : super.spans(s, &out)
    }
    override func hasDeck(_ s: Float) -> Bool { s <= m0 || s >= m1 }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        let off = offset(t)
        if !lastOff.isNaN && ball.grounded && m0 <= ball.s && ball.s <= m1 { ball.u += off - lastOff }
        lastOff = off
    }
    override func reset() { lastOff = .nan }
}

/// Spinning logs push the ball sideways.
final class ConveyorPiece: Piece {
    let dir: Float
    let strength: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ dir: Float, _ strength: Float) {
        self.dir = dir; self.strength = strength
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    var c0: Float { s0 + 1 }
    var c1: Float { s1 - 1 }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int { s > c0 && s < c1 ? 0 : super.spans(s, &out) }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if ball.grounded && c0 <= ball.s && ball.s <= c1 { ball.pushU(dir * strength * dt) }
    }
}

/// Big wooden mallet swinging across the track.
final class MalletPiece: Piece {
    let arm: Float
    let amp: Float
    let period: Float
    let phase: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ arm: Float, _ amp: Float, _ period: Float, _ phase: Float) {
        self.arm = arm; self.amp = amp; self.period = period; self.phase = phase
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    var pivotS: Float { (s0 + s1) * 0.5 }
    let headR: Float = 0.5
    let headHalf: Float = 0.6
    var pivotH: Float { arm + headR + 0.05 }
    private var lastSide: Float = 0
    func angle(_ t: Float) -> Float { amp * Kt.sin(2 * PI_F * t / period + phase) }
    func angVel(_ t: Float) -> Float { amp * Kt.cos(2 * PI_F * t / period + phase) * 2 * PI_F / period }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        let a = angle(t)
        let hu = arm * Kt.sin(a)
        let hh = pivotH - arm * Kt.cos(a)
        let side = Kt.sign(Kt.sin(a))
        if abs(ball.s - pivotS) < 12 && side != lastSide && lastSide != 0 { ev.onSwingNear() }
        lastSide = side
        if abs(ball.s - pivotS) < headHalf + Phys.R && abs(ball.u - hu) < headR + Phys.R
            && hh - headR < Phys.R * 2 + (ball.y - 0).coerceAtMost(0) {
            if ball.hitCooldown <= 0 {
                let w = angVel(t) * arm * Kt.cos(a)
                let dir: Float
                if abs(w) > 0.5 { dir = Kt.sign(w) } else { let sg = Kt.sign(ball.u - hu); dir = sg == 0 ? 1 : sg }
                ball.vPush = dir * (7 + abs(w) * 0.6)
                ball.vCtrl = 0
                ball.hitCooldown = 0.35
                ev.onHit(1)
            }
        }
    }
}

/// Rotating bar around a center post.
final class SweeperPiece: Piece {
    let omega: Float
    let phase: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ omega: Float, _ phase: Float) {
        self.omega = omega; self.phase = phase
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    var centerS: Float { (s0 + s1) * 0.5 }
    var barLen: Float { width * 0.5 - 0.1 }
    let postR: Float = 0.2
    func angle(_ t: Float) -> Float { omega * t + phase }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        let ds = ball.s - centerS
        let du = ball.u
        let d2 = ds * ds + du * du
        // post
        let minD = postR + Phys.R
        if d2 < minD * minD && d2 > 1e-5 {
            let d = Kt.sqrt(d2)
            let nx = ds / d; let ny = du / d
            ball.s = centerS + nx * minD
            ball.u = ny * minD
            if ny != 0 { ball.pushU(ny * 3) }
            if nx < 0 { ball.vs *= 0.5 }
        }
        // bar (both arms): distance from ball to the line through the center
        let a = angle(t)
        let bx = Kt.cos(a); let by = Kt.sin(a)
        let along = ds * bx + du * by
        if abs(along) < barLen {
            let perp = -ds * by + du * bx
            if abs(perp) < Phys.R + 0.14 && ball.hitCooldown <= 0 {
                let tang = omega * along // tangential speed of the bar at that point
                let pdir = abs(tang) > 0.1 ? Kt.sign(tang) : Kt.sign(perp)
                // perpendicular direction in (s,u) is (-by, bx)
                ball.pushU(bx * pdir * (5 + abs(tang)))
                ball.vs = Kt.max(ball.vs + (-by) * pdir * 3, ball.vs * 0.6)
                ball.hitCooldown = 0.3
                ev.onHit(0.8)
            }
        }
    }
}

/// Blocks sliding in from the sides.
final class PusherPiece: Piece {
    /// each block: [s, side(+1/-1), phase]
    let blocks: [[Float]]
    let period: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ blocks: [[Float]], _ period: Float) {
        self.blocks = blocks; self.period = period
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    let halfS: Float = 0.45
    let halfU: Float = 0.6
    func offset(_ i: Int, _ t: Float) -> Float {
        let b = blocks[i]
        let travel = width * 0.5 + halfU - 0.1
        let p = ((t / period + b[2]).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
        // dwell outside, push in quickly, retract
        let e: Float
        if p < 0.35 { e = 0 }
        else if p < 0.5 { e = smooth((p - 0.35) / 0.15) }
        else if p < 0.65 { e = 1 }
        else if p < 0.9 { e = 1 - smooth((p - 0.65) / 0.25) }
        else { e = 0 }
        let outU = width * 0.5 + halfU + 0.15
        return b[1] * (outU - e * travel)
    }
    private func smooth(_ x: Float) -> Float { x * x * (3 - 2 * x) }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        for i in blocks.indices {
            let bs = blocks[i][0]
            let bu = offset(i, t)
            let dsx = ball.s - bs; let dux = ball.u - bu
            let ox = halfS + Phys.R - abs(dsx)
            let oy = halfU + Phys.R - abs(dux)
            if ox > 0 && oy > 0 {
                if oy < ox {
                    ball.u += Kt.sign(dux) * oy
                    let bv = (offset(i, t + 0.02) - bu) / 0.02
                    if ball.hitCooldown <= 0 { ball.vPush = bv * 1.1 + Kt.sign(dux) * 2; ball.vCtrl = 0; ball.hitCooldown = 0.25; ev.onHit(0.7) }
                } else {
                    ball.s += Kt.sign(dsx) * ox
                    if dsx < 0 { ball.vs *= 0.3 }
                    if ball.hitCooldown <= 0 { ball.hitCooldown = 0.25; ev.onHit(0.5) }
                }
            }
        }
    }
}

final class SplitPiece: Piece {
    let laneW: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ laneW: Float) {
        self.laneW = laneW
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    var c: Float { width * 0.5 - laneW * 0.5 }
    var e0: Float { s0 + 1.0 }
    var e1: Float { s1 - 1.0 }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        if s < e0 || s > e1 { return super.surface(s, u, t) }
        return abs(abs(u) - c) <= laneW * 0.5 ? 0 : .nan
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        if s < e0 || s > e1 { return super.spans(s, &out) }
        out[0] = -width * 0.5; out[1] = -width * 0.5 + laneW
        out[2] = width * 0.5 - laneW; out[3] = width * 0.5
        return 4
    }
}

/// Barrels rolling towards the player.
final class BarrelPiece: Piece {
    let lanes: [Float]
    let speed: Float
    let spacing: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ lanes: [Float], _ speed: Float, _ spacing: Float) {
        self.lanes = lanes; self.speed = speed; self.spacing = spacing
        super.init(s0, s1, width)
    }
    override var hazard: Bool { true }
    let barrelR: Float = 0.4
    let halfLen: Float = 0.5
    var count: Int { lanes.count }
    /// s position of barrel i; may be outside [s0, s1] when hidden.
    func barrelS(_ i: Int, _ t: Float) -> Float {
        let cycle = len + 2
        let p = ((t * speed + Float(i) * spacing).truncatingRemainder(dividingBy: cycle) + cycle).truncatingRemainder(dividingBy: cycle)
        return s1 + 1 - p
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        for i in lanes.indices {
            let bs = barrelS(i, t)
            if bs < s0 || bs > s1 { continue }
            if abs(ball.s - bs) < barrelR + Phys.R && abs(ball.u - lanes[i]) < halfLen + Phys.R && ball.hitCooldown <= 0 {
                ball.vs = -2
                let d = ball.u - lanes[i]
                ball.vPush = (abs(d) < 0.05 ? 1 : Kt.sign(d)) * 5
                ball.vCtrl = 0
                if ball.grounded { ball.grounded = false; ball.vy = 3 }
                ball.hitCooldown = 0.4
                ev.onHit(1)
            }
        }
    }
}

/// Planks drop shortly after the ball rolls over them.
final class CollapsePiece: Piece {
    override var hazard: Bool { true }
    let step: Float = 0.34
    let count: Int
    var dropStart: [Float]
    var time: Float = 0
    override init(_ s0: Float, _ s1: Float, _ width: Float) {
        let c = Kt.toInt((s1 - s0 - 1) / 0.34)
        count = c
        dropStart = [Float](repeating: -1, count: c)
        super.init(s0, s1, width)
    }
    func plankS(_ i: Int) -> Float { s0 + 0.5 + Float(i) * step + step * 0.5 }
    func drop(_ i: Int) -> Float { dropStart[i] < 0 ? 0 : Kt.max(0, time - dropStart[i] - 0.45) }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        let i = Kt.toInt((s - s0 - 0.5) / step)
        if i >= 0 && i < count && drop(i) > 0.12 { return .nan }
        return super.surface(s, u, t)
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        s > s0 + 0.45 && s < s0 + 0.5 + Float(count) * step ? 0 : super.spans(s, &out)
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        time = t
        for i in 0..<count where dropStart[i] < 0 && ball.s > plankS(i) - 0.6 { dropStart[i] = t }
    }
    override func reset() {
        for i in dropStart.indices { dropStart[i] = -1 }
        time = 0
    }
}

/// A narrow plank bridge (no rails).
final class NarrowPiece: PlainPiece {
    init(_ s0: Float, _ s1: Float, _ width: Float) { super.init(s0, s1, width, false) }
    override var hazard: Bool { true }
}

/// Kotlin collection helpers with JVM semantics.
enum KtSort {
    /// `java.lang.Float.compare` (total order: -0.0 < 0.0, NaN largest).
    @inline(__always)
    static func compare(_ a: Float, _ b: Float) -> Int {
        if a < b { return -1 }
        if a > b { return 1 }
        let x = Kt.floatToIntBits(a), y = Kt.floatToIntBits(b)
        return x == y ? 0 : (x < y ? -1 : 1)
    }

    /// Kotlin `sortedBy { key }` for Float keys: stable merge order (ties keep their original order).
    static func stableSortedBy<T>(_ items: [T], _ key: (T) -> Float) -> [T] {
        if items.count < 2 { return items }
        let keyed = items.enumerated().map { (i: $0.offset, k: key($0.element), v: $0.element) }
        return keyed.sorted { a, b in
            let c = compare(a.k, b.k)
            return c != 0 ? c < 0 : a.i < b.i
        }.map { $0.v }
    }
}
