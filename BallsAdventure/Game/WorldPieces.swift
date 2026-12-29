import Foundation
import GameKit

// Android 1.1 pieces: the jump pad (from level 4) and the signature obstacle of each new world
// (Snowy Peaks ice, Desert Oasis dunes, Lantern Night lantern bridge, Candy Land gumdrops).
// They are placed over plain stretches by `WorldFeatures`, so the track itself never changes.

private let PI_F = Float(Double.pi)

/// A spring pad in front of a short gap: rolling over it throws the ball across.
final class JumpPadPiece: PlainPiece {
    let padS0: Float
    let gapLen: Float
    /// The level speed: the pad throws at least this fast, so a slow ball still clears the gap.
    let launchSpeed: Float
    init(_ s0: Float, _ s1: Float, _ width: Float, _ rails: Bool, padS0: Float, gapLen: Float, launchSpeed: Float) {
        self.padS0 = padS0; self.gapLen = gapLen; self.launchSpeed = launchSpeed
        super.init(s0, s1, width, rails)
    }
    static let PAD_LEN: Float = 1.2
    var padS1: Float { padS0 + JumpPadPiece.PAD_LEN }
    var gapS0: Float { padS1 + 0.6 }
    var gapS1: Float { gapS0 + gapLen }
    var padW: Float { Kt.min(width - 0.4, 1.9) }
    override var hazard: Bool { true }
    override func forceSpeed(_ s: Float) -> Bool { s >= padS0 && s < gapS1 }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float { s > gapS0 && s < gapS1 ? .nan : super.surface(s, u, t) }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int { s > gapS0 - 0.05 && s < gapS1 + 0.05 ? 0 : super.spans(s, &out) }
    override func hasDeck(_ s: Float) -> Bool { s <= gapS0 || s >= gapS1 }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if ball.grounded && padS0 <= ball.s && ball.s <= padS1 && abs(ball.u) < padW * 0.5 + 0.25 {
            ball.grounded = false
            ball.vy = Phys.BOUNCE_VY
            ball.vs = Kt.max(ball.vs, launchSpeed)
            ev.onBounce()
        }
    }
}

/// Snowy Peaks: an icy deck. Steering and braking barely grip, so the ball keeps sliding.
final class IcePiece: PlainPiece {
    override var hazard: Bool { true }
    override var grip: Float { 0.4 }
    var sheetS0: Float { s0 + 0.6 }
    var sheetS1: Float { s1 - 0.6 }
}

/// Desert Oasis: sand dunes rolling along the deck. At speed the ball hops off each crest.
final class DunePiece: PlainPiece {
    let amp: Float
    let waves: Int
    init(_ s0: Float, _ s1: Float, _ width: Float, _ rails: Bool, amp: Float, waveLen: Float) {
        self.amp = amp
        waves = Swift.max(1, Kt.toInt((s1 - s0 - 2) / waveLen))
        super.init(s0, s1, width, rails)
    }
    override var hazard: Bool { true }
    var d0: Float { s0 + 1 }
    var d1: Float { s1 - 1 }
    var lambda: Float { (d1 - d0) / Float(waves) }
    func height(_ s: Float) -> Float {
        if s <= d0 || s >= d1 { return 0 }
        return amp * 0.5 * (1 - Kt.cos(2 * PI_F * (s - d0) / lambda))
    }
    override func deckSlope(_ s: Float) -> Float {
        if s <= d0 || s >= d1 { return 0 }
        let k = 2 * PI_F / lambda
        return amp * 0.5 * k * Kt.sin(k * (s - d0))
    }
    private func curvature(_ s: Float) -> Float {
        if s <= d0 || s >= d1 { return 0 }
        let k = 2 * PI_F / lambda
        return amp * 0.5 * k * k * Kt.cos(k * (s - d0))
    }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        abs(u) <= width * 0.5 ? height(s) : .nan
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        guard ball.grounded else { return }
        // the deck curves away faster than gravity can hold the ball: it takes off from the crest
        let c = curvature(ball.s)
        if c < 0 && ball.vs * ball.vs * -c > Phys.G * 0.9 && deckSlope(ball.s) > 0 {
            ball.grounded = false
            ball.vy = ball.vs * deckSlope(ball.s) + 0.8
        }
        // rolling up a dune costs speed, rolling down gains it
        ball.vs -= deckSlope(ball.s) * Phys.G * 0.12 * dt
    }
}

/// Lantern Night: a bridge whose lanterns go out one after another once you step on it.
/// Planks fall away where the light is gone, so keep rolling.
final class LanternPiece: PlainPiece {
    let lightSpeed: Float
    let delay: Float = 1.0
    let step: Float = 0.34
    let count: Int
    var dropStart: [Float]
    private(set) var entered: Float = -1
    private(set) var time: Float = 0
    init(_ s0: Float, _ s1: Float, _ width: Float, lightSpeed: Float) {
        self.lightSpeed = lightSpeed
        count = Kt.toInt((s1 - s0 - 1) / 0.34)
        dropStart = [Float](repeating: -1, count: count)
        super.init(s0, s1, width, false)
    }
    override var hazard: Bool { true }
    func plankS(_ i: Int) -> Float { s0 + 0.5 + Float(i) * step + step * 0.5 }
    /// s up to which the lights are out (behind the ball's entry point it is dark first).
    var darkUntil: Float { entered < 0 ? -Float.infinity : s0 + 0.5 + lightSpeed * Kt.max(0, time - entered - delay) }
    func lit(_ s: Float) -> Bool { s >= darkUntil }
    func drop(_ i: Int) -> Float { dropStart[i] < 0 ? 0 : Kt.max(0, time - dropStart[i] - 0.25) }
    override func surface(_ s: Float, _ u: Float, _ t: Float) -> Float {
        let i = Kt.toInt((s - s0 - 0.5) / step)
        if i >= 0 && i < count && drop(i) > 0.1 { return .nan }
        return super.surface(s, u, t)
    }
    override func spans(_ s: Float, _ out: inout [Float]) -> Int {
        s > s0 + 0.45 && s < s0 + 0.5 + Float(count) * step ? 0 : super.spans(s, &out)
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        if entered < 0 && ball.s > s0 + 0.3 { entered = t; ev.onSwingNear() }
        tick(t)
    }
    /// Keeps the lights going out after the ball has left the bridge.
    func tick(_ t: Float) {
        time = t
        if entered < 0 { return }
        let dark = darkUntil
        for i in 0..<count where dropStart[i] < 0 && plankS(i) < dark { dropStart[i] = t }
    }
    override func reset() {
        for i in dropStart.indices { dropStart[i] = -1 }
        entered = -1
        time = 0
    }
}

/// Candy Land: giant gumdrops on the deck that bounce the ball away.
final class GumdropPiece: PlainPiece {
    /// each drop: [s, u, radius]
    let drops: [[Float]]
    private(set) var lastHit: [Float]
    private(set) var time: Float = 0
    init(_ s0: Float, _ s1: Float, _ width: Float, _ rails: Bool, drops: [[Float]]) {
        self.drops = drops
        lastHit = [Float](repeating: -10, count: drops.count)
        super.init(s0, s1, width, rails)
    }
    override var hazard: Bool { true }
    func height(_ i: Int) -> Float { drops[i][2] * 1.25 }
    /// 0..1 squash of drop i after a hit.
    func wobble(_ i: Int) -> Float {
        let a = time - lastHit[i]
        return a < 0 || a > 0.6 ? 0 : Kt.exp(-a * 7) * Kt.sin(a * 32)
    }
    override func update(_ ball: Ball, _ t: Float, _ dt: Float, _ ev: PieceEvents) {
        time = t
        for i in drops.indices {
            let d = drops[i]
            let ds = ball.s - d[0], du = ball.u - d[1]
            let minD = d[2] + Phys.R
            let d2 = ds * ds + du * du
            if d2 >= minD * minD || d2 < 1e-6 { continue }
            let dist = Kt.sqrt(d2)
            let nx = ds / dist, ny = du / dist
            ball.s = d[0] + nx * minD
            ball.u = d[1] + ny * minD
            if ball.hitCooldown <= 0 {
                // springy candy: thrown sideways and back, with a little hop
                ball.vPush = (abs(ny) < 0.2 ? (du >= 0 ? 1 : -1) : Kt.sign(ny)) * 6.5
                ball.vCtrl = 0
                if nx < 0 { ball.vs = Kt.min(ball.vs * -0.35, -1.2) }
                if ball.grounded { ball.grounded = false; ball.vy = 3.2 }
                ball.hitCooldown = 0.3
                lastHit[i] = t
                ev.onHit(0.6)
            }
        }
    }
    override func reset() {
        for i in lastHit.indices { lastHit[i] = -10 }
        time = 0
    }
}
