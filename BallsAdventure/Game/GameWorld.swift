import Foundation
import GameKit

// Port of Kotlin `game/GameWorld.kt`: states, input, physics step (track space s/u/y), coins, stars.
// Float maths keep the Kotlin operation order; exp/sin/cos/tan go through Double like the JVM.

enum WorldState: CaseIterable { case ATTRACT, STORE, READY, PLAYING, FALLING, WON, FAILED }

/// Callbacks for audio / haptics / UI. Invoked on the thread that calls `GameWorld.update`.
/// (Kotlin has empty default bodies; here every method is required so a mismatched signature
/// in a conformer is a compile error instead of a silently ignored event.)
protocol WorldListener: AnyObject {
    func onStart()
    func onCoin(_ collected: Int, _ total: Int)
    func onJump()
    func onLand(_ strength: Float)
    func onBoost()
    func onHit(_ strength: Float)
    func onSwing()
    func onSplash()
    func onCheckpoint()
    func onWin(_ stars: Int, _ coins: Int)
    func onFail()
    func onRespawn()
    func onRolling(_ speed: Float, _ grounded: Bool)
}

/// Visual effect requests consumed by the renderer.
protocol EffectSink: AnyObject {
    func splash(_ x: Float, _ y: Float, _ z: Float)
    func sparkle(_ x: Float, _ y: Float, _ z: Float)
    func dust(_ x: Float, _ y: Float, _ z: Float, _ amount: Float)
    func confetti(_ x: Float, _ y: Float, _ z: Float)
    func boostBurst(_ x: Float, _ y: Float, _ z: Float)
}

/// Touch input shared between the UI thread and the render thread.
/// `dx` / `dyFromStart` must be in the same units as `screenW` / `screenH` (e.g. points).
final class GameInput {
    private let lock = NSLock()
    private var dx: Float = 0
    private var touching = false
    private var dyRel: Float = 0
    private var downEvents = 0
    var screenW: Float = 720
    var screenH: Float = 1600

    init() {}

    func down() { lock.lock(); touching = true; dyRel = 0; downEvents += 1; lock.unlock() }
    func move(_ ddx: Float, _ dyFromStart: Float) { lock.lock(); dx += ddx; dyRel = dyFromStart; lock.unlock() }
    func up() { lock.lock(); touching = false; dyRel = 0; lock.unlock() }

    final class Snapshot {
        var dx: Float = 0
        var touching = false
        var dyRel: Float = 0
        var downs = 0
        init() {}
    }

    func consume(_ out: Snapshot) {
        lock.lock()
        out.dx = dx; out.touching = touching; out.dyRel = dyRel; out.downs = downEvents
        dx = 0; downEvents = 0
        lock.unlock()
    }
}

final class GameWorld {
    let listener: WorldListener
    private(set) var level: Level?
    let ball = Ball()
    private(set) var state: WorldState = .ATTRACT
    private(set) var time: Float = 0
    private(set) var stateTime: Float = 0
    var sensitivity: Float = 1
    var effects: EffectSink?
    let input = GameInput()
    private let snap = GameInput.Snapshot()

    private(set) var coinsCollected = 0
    private(set) var collected: [Bool] = []
    private var checkpointS: Float = -1
    private var lastSafeS: Float = 0
    private var splashed = false
    private var lateralInput: Float = 0
    private var speedFactor: Float = 1
    private var rollTimer: Float = 0
    private(set) var lastStars = 0

    var progress: Float {
        guard let l = level else { return 0 }
        return (ball.s / l.finishS).coerceIn(0, 1)
    }
    var totalCoins: Int { level?.coins.count ?? 0 }

    private var tmp: [Float] = [0, 0, 0]

    /// Kotlin's anonymous `PieceEvents` object.
    private final class Events: PieceEvents {
        unowned let w: GameWorld
        init(_ w: GameWorld) { self.w = w }
        func onBoost() {
            w.listener.onBoost()
            w.effects?.boostBurst(w.ball.pos[0], w.ball.pos[1], w.ball.pos[2])
        }
        func onBounce() { w.listener.onJump() }
        func onHit(_ strength: Float) { w.listener.onHit(strength) }
        func onSwingNear() { w.listener.onSwing() }
    }
    private lazy var pieceEvents: Events = Events(self)

    init(_ listener: WorldListener) {
        self.listener = listener
    }

    func setLevel(_ l: Level) {
        level = l
        collected = [Bool](repeating: false, count: l.coins.count)
        coinsCollected = 0
        checkpointS = -1
        placeBall(3.5)
        time = 0
        l.reset()
    }

    private func placeBall(_ s: Float) {
        guard let l = level else { return }
        ball.s = s; ball.u = 0
        ball.vs = 0; ball.vCtrl = 0; ball.vPush = 0; ball.vy = 0
        ball.grounded = true; ball.boost = 0; ball.hitCooldown = 0
        let sy = l.surfaceY(s, 0, time)
        ball.y = (sy.isNaN ? l.track.y(s) : sy) + Phys.R
        lastSafeS = s
        splashed = false
        updateWorldPos()
    }

    private func setState(_ s: WorldState) { state = s; stateTime = 0 }

    private func clearCollected() { for i in collected.indices { collected[i] = false } }

    func showAttract() {
        if level != nil {
            if state != .ATTRACT { placeBall(3.5); level?.reset(); clearCollected(); coinsCollected = 0 }
            setState(.ATTRACT)
        }
    }

    func showStore() { if level != nil { placeBall(4.5); setState(.STORE) } }

    func prepare() {
        guard let l = level else { return }
        l.reset()
        clearCollected()
        coinsCollected = 0
        checkpointS = -1
        time = 0
        placeBall(3.5)
        input.consume(snap)
        setState(.READY)
    }

    /// Retry after a fail; continues from the last checkpoint if one was reached.
    func retry() {
        guard let l = level else { return }
        l.reset()
        time = 0
        let from: Float = checkpointS > 0 ? checkpointS : 3.5
        if checkpointS <= 0 { clearCollected(); coinsCollected = 0 } else {
            for i in l.coins.indices where l.coins[i].s > checkpointS && collected[i] { collected[i] = false; coinsCollected -= 1 }
        }
        placeBall(from)
        input.consume(snap)
        setState(.READY)
    }

    func forceFail() { if state == .PLAYING || state == .READY { setState(.FAILED); listener.onFail() } }

    func update(_ frameDt: Float) {
        guard let l = level else { return }
        let dtTotal = Kt.min(frameDt, 0.05)
        input.consume(snap)
        if state == .READY && (snap.downs > 0 || abs(snap.dx) > 2) { setState(.PLAYING); listener.onStart() }
        // steering velocity from finger motion this frame
        let metresPerScreen = 6.2 * sensitivity
        lateralInput = snap.touching && dtTotal > 0
            ? (snap.dx / input.screenW * metresPerScreen / dtTotal).coerceIn(-Phys.LAT_MAX, Phys.LAT_MAX) : 0
        let dead = input.screenH * 0.04
        let range = input.screenH * 0.12
        let dyr = snap.dyRel
        if !snap.touching { speedFactor = 1 }
        else if dyr > dead { speedFactor = 1 - 0.45 * ((dyr - dead) / range).coerceIn(0, 1) }
        else if dyr < -dead { speedFactor = 1 + 0.15 * ((-dyr - dead) / range).coerceIn(0, 1) }
        else { speedFactor = 1 }
        let steps = Swift.max(1, Kt.toInt((dtTotal / (Float(1) / Float(120))).rounded(.up)))
        let dt = dtTotal / Float(steps)
        for _ in 0..<steps { step(l, dt) }
        stateTime += dtTotal
        rollTimer += dtTotal
        if rollTimer > 0.05 {
            rollTimer = 0
            let playing = state == .PLAYING || state == .WON
            listener.onRolling(playing ? abs(ball.vs) : 0, ball.grounded)
        }
    }

    private func step(_ l: Level, _ dt: Float) {
        time += dt
        let b = ball
        let tr = l.track
        let active = state == .PLAYING || state == .FALLING || state == .WON
        // obstacles keep animating in every state
        if state == .STORE {
            spinInPlace(dt)
            return
        }
        let p = l.pieceAt(b.s)
        if !active {
            updateWorldPos()
            if state == .ATTRACT || state == .READY { for pc in l.pieces { if let c = pc as? CollapsePiece { c.time = time } } }
            return
        }
        if b.hitCooldown > 0 { b.hitCooldown -= dt }
        if b.boost > 0 { b.boost -= dt }
        // forward speed
        let target: Float
        switch state {
        case .PLAYING: target = l.speed * speedFactor * (b.boost > 0 ? 1.45 : 1)
        case .WON: target = 0
        default: target = b.vs * 0.98
        }
        let accel: Float = target > b.vs ? 7 : 9
        b.vs += (target - b.vs).coerceIn(-accel * dt, accel * dt)
        if state == .PLAYING && p.forceSpeed(b.s) { b.vs = Kt.max(b.vs, l.speed) }
        if b.grounded && state != .FALLING { b.vs -= tr.slope(b.s) * Phys.G * 0.15 * dt }

        // lateral
        if state == .PLAYING {
            let k = 1 - Kt.exp(-22 * dt)
            b.vCtrl += (lateralInput - b.vCtrl) * k
        } else { b.vCtrl *= Kt.exp(-4 * dt) }
        b.vPush *= Kt.exp(-2.6 * dt)
        if b.grounded {
            // centrifugal push on curves
            b.pushU(-b.vs * b.vs * tr.curvature(b.s) * 0.5 * dt)
        }
        if state != .FALLING { p.update(b, time, dt, pieceEvents) }
        // keep collapse pieces ticking even after passing
        b.u += (b.vCtrl + b.vPush) * dt
        let prevS = b.s
        b.s += b.vs * dt

        // vertical
        let surf = l.surfaceY(b.s, b.u, time)
        if b.grounded {
            if surf.isNaN {
                b.grounded = false
                b.vy = b.vs * (tr.y(prevS) - tr.y(prevS - 0.25)) / 0.25
                if let g = p as? GapPiece, b.s >= g.launchS { listener.onJump() }
            } else {
                b.y = surf + Phys.R
                b.vy = 0
            }
        } else {
            b.vy -= Phys.G * dt
            b.y += b.vy * dt
            if !surf.isNaN && b.vy <= 0 && b.y - Phys.R <= surf && b.y - Phys.R > surf - 0.55 {
                let impact = -b.vy
                b.y = surf + Phys.R
                b.vy = 0
                b.grounded = true
                if impact > 3 {
                    listener.onLand((impact / 10).coerceIn(0.2, 1))
                    effects?.dust(b.pos[0], surf, b.pos[2], (impact / 8).coerceIn(0.3, 1))
                }
            }
        }
        // rails
        let pc = l.pieceAt(b.s)
        if pc.rails && b.grounded {
            let lim = pc.halfWidth(b.s) - Phys.R - 0.1
            if b.u > lim { b.u = lim; if b.vPush > 0 { b.vPush = -b.vPush * 0.3 }; if b.vCtrl > 0 { b.vCtrl = 0 } }
            if b.u < -lim { b.u = -lim; if b.vPush < 0 { b.vPush = -b.vPush * 0.3 }; if b.vCtrl < 0 { b.vCtrl = 0 } }
        }
        if b.grounded && !pc.hazard { lastSafeS = b.s }

        updateWorldPos()
        rollBall(dt)

        // coins
        if state == .PLAYING {
            let coins = l.coins
            for i in coins.indices {
                if collected[i] { continue }
                let c = coins[i]
                let dsx = c.s - b.s
                if dsx > 1.2 || dsx < -1.2 { continue }
                let du = c.u - b.u
                let dy = c.y - b.y
                if dsx * dsx + du * du + dy * dy < 0.72 * 0.72 {
                    collected[i] = true
                    coinsCollected += 1
                    tr.world(c.s, c.u, &tmp)
                    effects?.sparkle(tmp[0], c.y, tmp[2])
                    listener.onCoin(coinsCollected, coins.count)
                }
            }
            // checkpoint
            for cp in l.checkpoints where checkpointS < cp.flagS && b.s >= cp.flagS { checkpointS = cp.flagS; listener.onCheckpoint() }
            // finish
            if b.s >= l.finishS {
                setState(.WON)
                let frac: Float = coins.isEmpty ? 1 : Float(coinsCollected) / Float(coins.count)
                if frac >= 0.8 || l.easy && frac >= 0.5 { lastStars = 3 }
                else if frac >= 0.45 || l.easy { lastStars = 2 }
                else { lastStars = 1 }
                effects?.confetti(b.pos[0], b.pos[1] + 2, b.pos[2])
                listener.onWin(lastStars, coinsCollected)
            }
            // fell off
            if !b.grounded && b.y < tr.y(b.s) - 1.6 && state == .PLAYING { setState(.FALLING) }
        }
        if state == .WON && b.s > l.endS - 1 { b.s = l.endS - 1; b.vs = 0 }
        // water
        if !splashed && b.y < Phys.R * 0.4 {
            splashed = true
            effects?.splash(b.pos[0], 0, b.pos[2])
            listener.onSplash()
            if state == .PLAYING { setState(.FALLING) }
        }
        if state == .FALLING {
            if splashed { b.vs *= Kt.exp(-3 * dt); b.vPush *= Kt.exp(-3 * dt); b.vy = Kt.max(b.vy, -2); if b.y < -1.5 { b.y = -1.5 } }
            if splashed && stateTime > 0.9 {
                if l.easy {
                    // early levels are forgiving: drop the ball back on the track
                    l.reset()
                    placeBall(Kt.max(3.5, lastSafeS - 2))
                    setState(.PLAYING)
                    listener.onRespawn()
                } else {
                    setState(.FAILED)
                    listener.onFail()
                }
            }
        }
    }

    private func updateWorldPos() {
        guard let l = level else { return }
        l.track.world(ball.s, ball.u, &ball.pos)
        ball.pos[1] = ball.y
    }

    private func rollBall(_ dt: Float) {
        guard let l = level else { return }
        let yaw = l.track.yaw(ball.s)
        let fx = Kt.sin(yaw); let fz = -Kt.cos(yaw)
        let rx = Kt.cos(yaw); let rz = Kt.sin(yaw)
        let lat = ball.vCtrl + ball.vPush
        let vx = fx * ball.vs + rx * lat
        let vz = fz * ball.vs + rz * lat
        let sp = Kt.sqrt(vx * vx + vz * vz)
        if sp < 1e-4 { return }
        // axis = up x v
        rotate(vz / sp, 0, -vx / sp, sp * dt / Phys.R)
    }

    private func spinInPlace(_ dt: Float) {
        rotate(0, 1, 0, dt * 0.9)
        rotate(1, 0, 0, dt * 0.25)
        updateWorldPos()
    }

    private func rotate(_ ax: Float, _ ay: Float, _ az: Float, _ angle: Float) {
        let h = angle * 0.5
        let s = Kt.sin(h)
        let qx = ax * s; let qy = ay * s; let qz = az * s; let qw = Kt.cos(h)
        let x = ball.q[0]; let y = ball.q[1]; let z = ball.q[2]; let w = ball.q[3]
        // q = dq * q
        let n0 = qw * x + qx * w + qy * z - qz * y
        let n1 = qw * y - qx * z + qy * w + qz * x
        let n2 = qw * z + qx * y - qy * x + qz * w
        let n3 = qw * w - qx * x - qy * y - qz * z
        let n = Kt.sqrt(n0 * n0 + n1 * n1 + n2 * n2 + n3 * n3)
        ball.q[0] = n0 / n; ball.q[1] = n1 / n; ball.q[2] = n2 / n; ball.q[3] = n3 / n
    }
}
