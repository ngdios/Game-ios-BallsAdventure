import Foundation
import GameKit
@testable import BallsAdventure

/// Helpers mirroring `Golden/source/GoldenDump.kt` line by line (same hash, same fingerprints, same scripts).
enum Golden {
    private final class Token {}

    /// Golden JSON from the test bundle (synchronized folder resources), falling back to the source tree.
    static func url(_ name: String) -> URL {
        let bundle = Bundle(for: Token.self)
        if let u = bundle.url(forResource: name, withExtension: "json") { return u }
        if let u = bundle.url(forResource: name, withExtension: "json", subdirectory: "Golden") { return u }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Golden").appendingPathComponent(name + ".json")
    }

    static func json(_ name: String) -> Any {
        let u = url(name)
        guard let d = try? Data(contentsOf: u), let o = try? JSONSerialization.jsonObject(with: d) else {
            fatalError("missing golden file \(u.path)")
        }
        return o
    }

    // MARK: 64-bit FNV-1a over 32-bit words (Kotlin `class H`)

    struct H {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        mutating func i(_ v: Int) { h = (h ^ UInt64(UInt32(truncatingIfNeeded: v))) &* 1_099_511_628_211 }
        mutating func f(_ v: Float) { i(Kt.floatToIntBits(v)) }
        mutating func b(_ v: Bool) { i(v ? 1 : 0) }
        var hex: String { String(h, radix: 16) }
    }

    static func bits(_ v: Float) -> Int { Kt.floatToIntBits(v) }

    // MARK: level fingerprint (Kotlin `levelJson`)

    static func typeChar(_ p: Piece) -> Character {
        switch p {
        case is StartPiece: return "S"
        case is CheckpointPiece: return "C"
        case is BoosterPiece: return "B"
        case is NarrowPiece: return "N"
        case is PlainPiece: return "P"
        case is FinishPiece: return "F"
        case is HalfPipePiece: return "H"
        case is GapPiece: return "G"
        case is BouncePiece: return "J"
        case is TiltPiece: return "T"
        case is HolesPiece: return "O"
        case is MovingPiece: return "M"
        case is ConveyorPiece: return "V"
        case is MalletPiece: return "L"
        case is SweeperPiece: return "W"
        case is PusherPiece: return "U"
        case is SplitPiece: return "X"
        case is BarrelPiece: return "R"
        case is CollapsePiece: return "K"
        default: return "?"
        }
    }

    static func params(_ p: Piece) -> [Float] {
        switch p {
        case let p as HalfPipePiece: return [p.flat, p.k]
        case let p as BoosterPiece: return [p.padS0, p.padS1, p.padW]
        case let p as CheckpointPiece: return [p.flagS]
        case let p as FinishPiece: return [p.gateS]
        case let p as GapPiece: return [p.rampLen, p.gapLen, p.launchS, p.landS]
        case let p as BouncePiece: return [p.padLen, p.gapLen, p.padS0, p.padS1, p.gapS0, p.gapS1]
        case let p as TiltPiece: return [p.maxAngle, p.period, p.phase]
        case let p as HolesPiece: return p.holes.flatMap { $0 }
        case let p as MovingPiece: return [p.platW, p.amp, p.period, p.phase, p.m0, p.m1]
        case let p as ConveyorPiece: return [p.dir, p.strength, p.c0, p.c1]
        case let p as MalletPiece: return [p.arm, p.amp, p.period, p.phase, p.pivotS, p.pivotH]
        case let p as SweeperPiece: return [p.omega, p.phase, p.centerS, p.barLen]
        case let p as PusherPiece: return p.blocks.flatMap { $0 } + [p.period]
        case let p as SplitPiece: return [p.laneW, p.c, p.e0, p.e1]
        case let p as BarrelPiece: return p.lanes + [p.speed, p.spacing]
        case let p as CollapsePiece: return [Float(p.count)]
        default: return []
        }
    }

    static let SURF_U: [Float] = [-2.25, -1.5, -0.75, -0.25, 0, 0.5, 1.0, 1.75, 2.5]
    static let SURF_T: [Float] = [0, 2.5]

    /// Same fields as one line of levels.json (hashes as hex strings, floats as int bits).
    static func levelFingerprint(_ n: Int) -> [String: String] {
        let l = LevelGenerator.generate(n, features: false)
        let tr = l.track
        var r: [String: String] = [:]
        r["n"] = String(n)
        r["speed"] = String(bits(l.speed))
        r["difficulty"] = String(bits(l.difficulty))
        r["easy"] = String(l.easy)
        r["palette"] = String(l.palette)
        r["finishS"] = String(bits(l.finishS))
        r["endS"] = String(bits(l.endS))
        r["checkpoints"] = String(l.checkpoints.count)
        var raw = H()
        raw.i(tr.n)
        for a in [tr.xs, tr.ys, tr.zs, tr.yaws] { for i in 0..<tr.n { raw.f(a[i]) } }
        r["trackN"] = String(tr.n)
        r["trackLen"] = String(bits(tr.length))
        r["trackHash"] = raw.hex
        var sh = H()
        var out: [Float] = [0, 0, 0]
        let kMax = Kt.toInt(tr.length / 0.3125) + 8
        for k in 0...kMax {
            let s = Float(k) * 0.3125
            sh.f(tr.x(s)); sh.f(tr.y(s)); sh.f(tr.z(s)); sh.f(tr.yaw(s)); sh.f(tr.slope(s)); sh.f(tr.curvature(s))
            tr.world(s, 0.8, &out); sh.f(out[0]); sh.f(out[1]); sh.f(out[2])
        }
        r["sampleHash"] = sh.hex
        var types = ""
        var ph = H()
        var index: [ObjectIdentifier: Int] = [:]
        for (i, p) in l.pieces.enumerated() {
            index[ObjectIdentifier(p)] = i
            let c = typeChar(p)
            types.append(c)
            ph.i(Int(c.asciiValue!)); ph.f(p.s0); ph.f(p.s1); ph.f(p.width); ph.f(p.len); ph.b(p.rails); ph.b(p.hazard)
            let pr = params(p)
            ph.i(pr.count); for v in pr { ph.f(v) }
        }
        r["types"] = types
        r["pieceHash"] = ph.hex
        var ch = H()
        ch.i(l.coins.count)
        for c in l.coins { ch.f(c.s); ch.f(c.u); ch.f(c.y) }
        r["coins"] = String(l.coins.count)
        r["coinHash"] = ch.hex
        var gh = H()
        var spanOut = [Float](repeating: 0, count: 16)
        var s: Float = -1
        while s <= l.endS + 1 {
            let p = l.pieceAt(s)
            gh.i(index[ObjectIdentifier(p)] ?? -1)
            for u in SURF_U { for t in SURF_T { gh.f(l.surfaceY(s, u, t)) } }
            let k = p.spans(s, &spanOut)
            gh.i(k); for j in 0..<k { gh.f(spanOut[j]) }
            gh.b(p.hasDeck(s)); gh.b(p.forceSpeed(s)); gh.f(p.halfWidth(s))
            s += 0.5
        }
        r["gridHash"] = gh.hex
        return r
    }

    /// JSON value → the string form used by `levelFingerprint`.
    static func str(_ v: Any?) -> String {
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        }
        if let s = v as? String { return s }
        return "nil"
    }

    // MARK: physics traces (Kotlin `trace`, `noInputTrace`)

    final class RecListener: WorldListener {
        var ev = H()
        var count = 0
        private func rec(_ code: Int, _ f: Float...) { ev.i(code); for v in f { ev.f(v) }; count += 1 }
        func onStart() { rec(1) }
        func onCoin(_ collected: Int, _ total: Int) { ev.i(2); ev.i(collected); ev.i(total); count += 1 }
        func onJump() { rec(3) }
        func onLand(_ strength: Float) { rec(4, strength) }
        func onBoost() { rec(5) }
        func onHit(_ strength: Float) { rec(6, strength) }
        func onSwing() { rec(7) }
        func onSplash() { rec(8) }
        func onCheckpoint() { rec(9) }
        func onWin(_ stars: Int, _ coins: Int) { ev.i(10); ev.i(stars); ev.i(coins); count += 1 }
        func onFail() { rec(11) }
        func onRespawn() { rec(12) }
        func onRolling(_ speed: Float, _ grounded: Bool) { ev.i(13); ev.f(speed); ev.b(grounded); count += 1 }
    }

    final class RecFx: EffectSink {
        var h = H()
        var count = 0
        func splash(_ x: Float, _ y: Float, _ z: Float) { h.i(1); h.f(x); h.f(y); h.f(z); count += 1 }
        func sparkle(_ x: Float, _ y: Float, _ z: Float) { h.i(2); h.f(x); h.f(y); h.f(z); count += 1 }
        func dust(_ x: Float, _ y: Float, _ z: Float, _ amount: Float) { h.i(3); h.f(x); h.f(y); h.f(z); h.f(amount); count += 1 }
        func confetti(_ x: Float, _ y: Float, _ z: Float) { h.i(4); h.f(x); h.f(y); h.f(z); count += 1 }
        func boostBurst(_ x: Float, _ y: Float, _ z: Float) { h.i(5); h.f(x); h.f(y); h.f(z); count += 1 }
    }

    static func ordinal(_ s: WorldState) -> Int { WorldState.allCases.firstIndex(of: s)! }

    static func stateHash(_ w: GameWorld, _ h: inout H) {
        let b = w.ball
        h.i(ordinal(w.state)); h.f(w.time); h.f(w.stateTime)
        h.f(b.s); h.f(b.u); h.f(b.y); h.f(b.vs); h.f(b.vCtrl); h.f(b.vPush); h.f(b.vy); h.b(b.grounded); h.f(b.boost); h.f(b.hitCooldown)
        for v in b.q { h.f(v) }
        for v in b.pos { h.f(v) }
        h.i(w.coinsCollected); h.f(w.progress); h.i(w.lastStars)
    }

    /// Same keys as Kotlin `stateJson` (all numbers as Int).
    static func stateSample(_ f: Int, _ w: GameWorld) -> [String: Any] {
        let b = w.ball
        return ["f": f, "st": ordinal(w.state), "t": bits(w.time), "stt": bits(w.stateTime), "s": bits(b.s), "u": bits(b.u),
                "y": bits(b.y), "vs": bits(b.vs), "vc": bits(b.vCtrl), "vp": bits(b.vPush), "vy": bits(b.vy), "g": b.grounded,
                "bo": bits(b.boost), "hc": bits(b.hitCooldown), "q": b.q.map(bits), "pos": b.pos.map(bits), "c": w.coinsCollected]
    }

    static let DT: [Float] = [Float(1) / 60, Float(1) / 60, Float(1) / 120, Float(1) / 90, Float(1) / 60, Float(1) / 30, 0.07, Float(1) / 144]
    static let DX: [Int] = [6, -9, 4, 0, -5, 12, -14, 3, 8, -2, -11, 7, 30, -30, 1, -1, 0, 18, -22, 5]
    static let DY: [Int] = [0, 0, 200, 0, -150, 0, 0, 300, -60, 0, 120, 0, -400, 0]

    static func autoTarget(_ w: GameWorld) -> Float {
        let l = w.level!
        let b = w.ball
        let p = l.pieceAt(b.s + 1.5)
        switch p {
        case let p as SplitPiece: return p.c
        case let p as MovingPiece: return p.offset(w.time)
        case let p as HolesPiece:
            var t: Float = 0
            for h in p.holes where h[0] - h[2] - 2 < b.s && b.s < h[0] + h[2] + 0.5 {
                t = h[1] > 0 ? (-p.width * 0.5 + (h[1] - h[3])) * 0.5 : ((h[1] + h[3]) + p.width * 0.5) * 0.5
            }
            return t
        default: return 0
        }
    }

    struct TraceResult {
        var frames = 0
        var retries = 0
        var chain = ""
        var events = 0
        var eventHash = ""
        var fx = 0
        var fxHash = ""
        var finalState = 0
        var coins = 0
        var stars = 0
        var samples: [[String: Any]] = []
    }

    /// One session: attract -> store -> ready -> play (mode 0: scripted finger, 1: autopilot, 2: hard steer) with retries.
    static func trace(_ n: Int, _ sensitivity: Float, _ maxFrames: Int, _ mode: Int) -> TraceResult {
        let lis = RecListener()
        let fx = RecFx()
        let w = GameWorld(lis)
        w.classicControls = true
        w.effects = fx
        w.sensitivity = sensitivity
        w.input.screenW = 1080
        w.input.screenH = 2400
        w.setLevel(LevelGenerator.generate(n, features: false))
        var chain = H()
        var samples: [[String: Any]] = []
        var frame = 0
        func tick(_ dt: Float) {
            w.update(dt)
            stateHash(w, &chain)
            if frame % 50 == 0 { samples.append(stateSample(frame, w)) }
            frame += 1
        }
        w.showAttract()
        for i in 0..<30 { tick(DT[i % DT.count]) }
        w.showStore()
        for i in 0..<30 { tick(DT[i % DT.count]) }
        w.showAttract()
        for i in 0..<5 { tick(DT[i % DT.count]) }
        w.prepare()
        var retries = 0
        var wonAt = -1
        var touching = false
        var f = 0
        while f < maxFrames {
            if mode == 0 {
                let phase = f % 97
                if f >= 4 && phase == 3 && !touching { w.input.down(); touching = true }
                if touching && phase == 94 { w.input.up(); touching = false }
                if touching {
                    let seg = (f / 23) % DX.count
                    let dx = DX[seg] * (f % 5 == 0 ? 2 : 1)
                    let dy = DY[(f / 41) % DY.count]
                    w.input.move(Float(dx), Float(dy))
                }
            } else if mode == 1 {
                if f == 4 { w.input.down(); touching = true }
                if touching && w.level != nil {
                    let dx = ((autoTarget(w) - w.ball.u) * 45).coerceIn(-60, 60)
                    w.input.move(dx, 0)
                }
            } else {
                // mode 2: hard steer (falls off / over half-pipe walls -> splash, respawn on easy levels)
                if f == 4 { w.input.down(); touching = true }
                if touching { w.input.move((f / 400) % 2 == 0 ? 60 : -60, 0) }
            }
            tick(DT[f % DT.count])
            if w.state == .FAILED {
                if retries >= 2 { break }
                retries += 1
                w.retry()
            }
            if w.state == .WON && wonAt < 0 { wonAt = f }
            if wonAt >= 0 && f - wonAt > 120 { break }
            f += 1
        }
        w.retry(); w.forceFail(); tick(DT[0])
        samples.append(stateSample(frame, w))
        var r = TraceResult()
        r.frames = frame; r.retries = retries; r.chain = chain.hex
        r.events = lis.count; r.eventHash = lis.ev.hex; r.fx = fx.count; r.fxHash = fx.h.hex
        r.finalState = ordinal(w.state); r.coins = w.coinsCollected; r.stars = w.lastStars
        r.samples = samples
        return r
    }

    /// The Android test: a single tap and no steering at 60 Hz.
    static func noInputTrace(_ n: Int) -> (frames: Int, t: Float, state: Int, stars: Int, coins: Int, chain: String, eventHash: String) {
        let lis = RecListener()
        let w = GameWorld(lis)
        w.classicControls = true
        w.setLevel(LevelGenerator.generate(n, features: false))
        w.prepare()
        w.input.down(); w.input.up()
        var chain = H()
        var t: Float = 0
        var frames = 0
        while t < 240 && w.state != .WON && w.state != .FAILED {
            w.update(Float(1) / 60); t += Float(1) / 60; frames += 1
            stateHash(w, &chain)
        }
        return (frames, t, ordinal(w.state), w.lastStars, w.coinsCollected, chain.hex, lis.ev.hex)
    }

    // MARK: noise inputs (Kotlin `genF`)

    @inline(__always)
    static func genF(_ i: Int, _ mul: Int, _ mod: Int, _ div: Float, _ off: Float) -> Float {
        Float((i * mul) % mod) / div - off
    }
}
