import Foundation
import CoreGraphics
import GameKit

// Port of Kotlin `engine/BallSkins.kt`: the 32 procedural ball skins (equirect albedo + object-space normal
// map) and the software-rendered store/level thumbnails.

/// Albedo (alpha = 1 - emissive mask) and object-space normal map (alpha = gloss mask) for a ball.
final class BallSkin {
    let albedo: TexData
    let normal: TexData
    init(_ albedo: TexData, _ normal: TexData) { self.albedo = albedo; self.normal = normal }
}

/// Points on the unit sphere bucketed by latitude for fast nearest-neighbour queries.
private final class SpherePoints {
    let pts: [SIMD3<Float>]
    let window: Float
    private static let buckets = 64
    /// Flattened buckets: indices of bucket b are `gridIdx[gridStart[b] ..< gridStart[b + 1]]` (insertion order).
    private let gridStart: [Int]
    private let gridIdx: [Int]

    init(_ pts: [SIMD3<Float>], _ window: Float) {
        self.pts = pts
        self.window = window
        var lists = [[Int]](repeating: [], count: SpherePoints.buckets)
        for (i, p) in pts.enumerated() { lists[SpherePoints.bucket(p.y)].append(i) }
        var start = [Int](); var idx = [Int]()
        for l in lists { start.append(idx.count); idx.append(contentsOf: l) }
        start.append(idx.count)
        gridStart = start; gridIdx = idx
    }

    @inline(__always)
    private static func bucket(_ y: Float) -> Int { Kt.toInt((y * 0.5 + 0.5) * Float(buckets)).coerceIn(0, buckets - 1) }

    /// out.0 = best dot, out.1 = second best dot; returns index of the best point.
    func nearest(_ x: Float, _ y: Float, _ z: Float, _ out: inout (Float, Float)) -> Int {
        var b1: Float = -2; var b2: Float = -2; var idx = 0
        let lo = SpherePoints.bucket(y - window); let hi = SpherePoints.bucket(y + window)
        for bk in lo...hi {
            var k = gridStart[bk]
            let e = gridStart[bk + 1]
            while k < e {
                let i = gridIdx[k]
                let p = pts[i]
                let d = p.x * x + p.y * y + p.z * z
                if d > b1 { b2 = b1; b1 = d; idx = i } else if d > b2 { b2 = d }
                k += 1
            }
        }
        out = (b1, b2)
        return idx
    }

    @inline(__always)
    func forEachNear(_ x: Float, _ y: Float, _ z: Float, _ f: (Int, Float) -> Void) {
        let lo = Kt.toInt(((y - window) * 0.5 + 0.5) * 64).coerceIn(0, 63)
        let hi = Kt.toInt(((y + window) * 0.5 + 0.5) * 64).coerceIn(0, 63)
        for bk in lo...hi {
            var k = gridStart[bk]
            let e = gridStart[bk + 1]
            while k < e {
                let i = gridIdx[k]
                let p = pts[i]
                f(i, p.x * x + p.y * y + p.z * z)
                k += 1
            }
        }
    }
}

private final class Px {
    var r: Float = 1; var g: Float = 1; var b: Float = 1
    var glow: Float = 0
    var h: Float = 0
    var gloss: Float = 1
    var hasN = false
    var nx: Float = 0; var ny: Float = 0; var nz: Float = 0
    @inline(__always) func reset() { r = 1; g = 1; b = 1; glow = 0; h = 0; gloss = 1; hasN = false }
    @inline(__always) func rgb(_ rr: Float, _ gg: Float, _ bb: Float) { r = rr; g = gg; b = bb }
    @inline(__always) func normal(_ x: Float, _ y: Float, _ z: Float) {
        let l = Kt.sqrt(x * x + y * y + z * z); nx = x / l; ny = y / l; nz = z / l; hasN = true
    }
}

enum BallSkins {
    static let W = 512
    static let H = 256
    private static let VERSION = 3
    private static let lock = NSLock()
    private static var cache: [Int: BallSkin] = [:]
    /// Kotlin `PI.toFloat()` (rounded to nearest; Swift's `Float.pi` is rounded toward zero).
    private static let PIf = Float(Double.pi)

    static func cached(_ id: Int) -> BallSkin? { lock.lock(); defer { lock.unlock() }; return cache[id] }

    static func skin(_ id: Int) -> BallSkin {
        if let c = cached(id) { return c }
        let a = TextureCache.loadFile("ball\(id)_a_v\(VERSION)")
        let n = TextureCache.loadFile("ball\(id)_n_v\(VERSION)")
        let s: BallSkin
        if let a = a, let n = n {
            s = BallSkin(a, n)
        } else {
            s = generate(id)
            TextureCache.saveFile("ball\(id)_a_v\(VERSION)", s.albedo)
            TextureCache.saveFile("ball\(id)_n_v\(VERSION)", s.normal)
        }
        lock.lock(); cache[id] = s; lock.unlock()
        return s
    }

    static func texture(_ id: Int) -> TexData { skin(id).albedo }

    // ---- shared helpers ---------------------------------------------------------------------

    @inline(__always) private static func clamp01(_ v: Float) -> Float { v < 0 ? 0 : (v > 1 ? 1 : v) }
    @inline(__always) private static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t)
    }
    @inline(__always) private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    @inline(__always) private static func fl(_ v: Float) -> Float { v.rounded(.down) }

    private static let PHI = Float((1.0 + (5.0).squareRoot()) / 2.0)
    private static func norm(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        let l = Kt.sqrt(x * x + y * y + z * z); return SIMD3<Float>(x / l, y / l, z / l)
    }

    private static let icosa: [SIMD3<Float>] = {
        var l = [SIMD3<Float>]()
        for a: Float in [-1, 1] { for b: Float in [-1, 1] {
            l.append(norm(0, a, b * PHI)); l.append(norm(a, b * PHI, 0)); l.append(norm(b * PHI, 0, a))
        } }
        return l
    }()
    private static let dodeca: [SIMD3<Float>] = {
        var l = [SIMD3<Float>]()
        let ip = 1 / PHI
        for a: Float in [-1, 1] { for b: Float in [-1, 1] {
            for c: Float in [-1, 1] { l.append(norm(a, b, c)) }
            l.append(norm(0, a * ip, b * PHI)); l.append(norm(a * ip, b * PHI, 0)); l.append(norm(b * PHI, 0, a * ip))
        } }
        return l
    }()

    private static func fib(_ n: Int, _ jitter: Float = 0, _ seed: Int64 = 1) -> [SIMD3<Float>] {
        let rng = Rng(seed)
        var out = [SIMD3<Float>]()
        out.reserveCapacity(n)
        for i in 0..<n {
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n)
            let r = Kt.sqrt(1 - y * y)
            let th = Float(i) * 2.399963
            let a = Kt.cos(th) * r + rng.range(-jitter, jitter)
            let b = y + rng.range(-jitter, jitter)
            let c = Kt.sin(th) * r + rng.range(-jitter, jitter)
            out.append(norm(a, b, c))
        }
        return out
    }

    private static func spacing(_ n: Int) -> Float { Kt.sqrt(4 * PIf / Float(n)) }

    private static func curve(_ n: Int, _ a: Float, _ b: Float, _ c: Float) -> [SIMD3<Float>] {
        (0..<n).map { i in
            let t = Float(i) / Float(n) * 2 * PIf
            return norm(a * Kt.cos(t) + b * Kt.cos(3 * t), a * Kt.sin(t) - b * Kt.sin(3 * t), c * Kt.sin(2 * t))
        }
    }

    private static func hsv(_ h: Float, _ s: Float, _ v: Float, _ out: Px) {
        let hh = Kt.rem(Kt.rem(h, 1) + 1, 1) * 6
        let i = Kt.toInt(fl(hh)); let f = hh - Float(i)
        let p = v * (1 - s); let q = v * (1 - s * f); let t = v * (1 - s * (1 - f))
        switch i {
        case 0: out.rgb(v, t, p)
        case 1: out.rgb(q, v, p)
        case 2: out.rgb(p, v, t)
        case 3: out.rgb(p, q, v)
        case 4: out.rgb(t, p, v)
        default: out.rgb(v, p, q)
        }
    }

    @inline(__always) private static func angle(_ dot: Float) -> Float { Kt.acos(dot.coerceIn(-1, 1)) }

    // constant tables hoisted out of the per-pixel code (Kotlin allocates them per pixel)
    private static let beachCols: [SIMD3<Float>] = [SIMD3(0.93, 0.16, 0.14), SIMD3(0.98, 0.98, 0.96), SIMD3(0.10, 0.42, 0.93),
                                                    SIMD3(1, 0.80, 0.10), SIMD3(0.98, 0.98, 0.96), SIMD3(0.12, 0.70, 0.34)]
    private static let beachValve = norm(0, 1, 0.12)
    private static let volleyCols: [SIMD3<Float>] = [SIMD3(0.98, 0.98, 0.96), SIMD3(1, 0.82, 0.12), SIMD3(0.12, 0.36, 0.85)]
    private static let coconutEyes: [SIMD3<Float>] = (0..<3).map { k in
        let a0 = Float(k) * 2.094
        return norm(Kt.cos(a0) * 0.22, 0.95, Kt.sin(a0) * 0.22)
    }

    // ---- generation ---------------------------------------------------------------------------

    private final class Ctx {
        let pts: SpherePoints?
        let radii: [Float]
        var tmp: (Float, Float) = (0, 0)
        let holes: [SIMD3<Float>] = [BallSkins.norm(-0.25, 0.45, 0.86), BallSkins.norm(0.25, 0.45, 0.86), BallSkins.norm(0, 0.08, 1)]

        init(_ id: Int) {
            switch id {
            case 3: pts = SpherePoints(BallSkins.fib(420), BallSkins.spacing(420) * 2.5)
            case 5: pts = SpherePoints(BallSkins.fib(80, 0.12, 55), BallSkins.spacing(80) * 3)
            case 6: pts = SpherePoints(BallSkins.fib(64, 0.14, 66), BallSkins.spacing(64) * 3)
            case 9: pts = SpherePoints(BallSkins.curve(320, 0.8, 0.2, 0.62), 0.35)
            case 20: pts = SpherePoints(BallSkins.fib(90, 0.18, 20), 0.5)
            case 22: pts = SpherePoints(BallSkins.curve(420, 0.8, 0.2, 0.62), 0.35)
            case 25: pts = SpherePoints(BallSkins.fib(170, 0.1, 25), BallSkins.spacing(170) * 3)
            case 26: pts = SpherePoints(BallSkins.fib(46, 0.12, 26), BallSkins.spacing(46) * 3)
            case 27: pts = SpherePoints(BallSkins.fib(52, 0.12, 27), BallSkins.spacing(52) * 3)
            default: pts = nil
            }
            radii = id == 20 ? (0..<90).map { Rng(Int64($0) * 7 + 3).range(0.05, 0.24) } : []
        }
    }

    private static func eval(_ id: Int, _ c: Ctx, _ x: Float, _ y: Float, _ z: Float, _ lon: Float, _ lat: Float, _ xx: Int, _ yy: Int, _ p: Px) {
        let cl = Kt.cos(lat)
        switch id {
        case 0: // lagoon marble: glassy swirls with golden flecks
            let t = Noise.fbm3(x * 2.2 + 3, y * 2.2, z * 2.2, 5, 5)
            let t2 = Noise.fbm3(x * 4, y * 4 + 2, z * 4, 3, 6)
            let sw = Kt.sin(y * 5 + t * 9 + x * 2 + t2 * 2)
            let m = smoothstep(-0.25, 0.95, sw)
            p.rgb(mix(0.03, 0.70, m), mix(0.30, 0.95, m), mix(0.66, 1.0, m))
            let vein = 1 - smoothstep(0.0, 0.06, abs(sw - 0.6))
            p.r = mix(p.r, 0.95, vein * 0.35); p.g = mix(p.g, 1, vein * 0.35); p.b = mix(p.b, 1, vein * 0.35)
            let fleck = smoothstep(0.80, 0.88, Noise.fbm3(x * 7, y * 7, z * 7, 2, 9))
            p.r = mix(p.r, 1, fleck * 0.8); p.g = mix(p.g, 0.82, fleck * 0.8); p.b = mix(p.b, 0.35, fleck * 0.8)
            p.glow = fleck * 0.15
        case 1: // beach ball gores with welded seams
            let gf = ((lon + PIf) / (2 * PIf)) * 6
            let seg = Kt.toInt(gf) % 6
            let edge = Kt.min(gf - fl(gf), 1 - (gf - fl(gf))) * (2 * PIf / 6) * cl
            let cap = abs(lat) > 1.22
            let col = cap ? SIMD3<Float>(0.98, 0.98, 0.96) : beachCols[seg]
            p.rgb(col.x, col.y, col.z)
            let seam: Float = cap ? 0 : 1 - smoothstep(0.0, 0.012, edge)
            let ring = 1 - smoothstep(0.0, 0.012, abs(abs(lat) - 1.22))
            p.h = (Kt.max(seam, ring)) * 0.006
            let v = beachValve
            let valve = angle(v.x * x + v.y * y + v.z * z)
            if valve < 0.06 { p.rgb(0.85, 0.85, 0.82); p.h = 0.012 * (1 - valve / 0.06) }
            p.gloss = 0.9
        case 2: // soccer
            var maxP: Float = -2
            for q in icosa { maxP = Kt.max(maxP, q.x * x + q.y * y + q.z * z) }
            var b1: Float = -2; var b2: Float = -2
            for q in dodeca { let d = q.x * x + q.y * y + q.z * z; if d > b1 { b2 = b1; b1 = d } else if d > b2 { b2 = d } }
            let pent = maxP > 0.935
            let seamHex: Float = pent ? 0 : 1 - smoothstep(0.0, 0.010, b1 - b2)
            let seamPent = 1 - smoothstep(0.0, 0.006, abs(maxP - 0.935))
            let seam = Kt.max(seamHex, seamPent)
            let leather = Noise.fbm3(x * 30, y * 30, z * 30, 2, 21)
            let cc: Float = pent ? 0.07 : 0.96
            p.rgb(cc * (0.97 + 0.03 * leather), cc * (0.97 + 0.03 * leather), cc)
            p.r = mix(p.r, 0.35, seam * 0.7); p.g = mix(p.g, 0.35, seam * 0.7); p.b = mix(p.b, 0.37, seam * 0.7)
            p.h = -seam * 0.012 + leather * 0.0015
            p.gloss = 1 - seam * 0.8
        case 3: // golf dimples
            let pts = c.pts!
            _ = pts.nearest(x, y, z, &c.tmp)
            let a = angle(c.tmp.0)
            let r: Float = 0.078
            let k = (a / r).coerceIn(0, 1)
            p.h = a < r ? -0.016 * (1 - k * k) : 0
            let ao: Float = a < r ? 0.06 * (1 - k) : 0
            p.rgb(0.97 - ao, 0.97 - ao, 0.96 - ao)
            p.gloss = 0.85
        case 4: // chrome
            let c0 = 0.86 + 0.06 * Noise.fbm3(x * 26, y * 2, z * 26, 2, 4)
            p.rgb(c0, c0, c0 * 1.02)
            p.h = Noise.fbm3(x * 40, y * 3, z * 40, 2, 41) * 0.0008
        case 5: // lava core: cooled plates with glowing cracks
            _ = c.pts!.nearest(x, y, z, &c.tmp)
            let gap = c.tmp.0 - c.tmp.1
            let crack = 1 - smoothstep(0.0, 0.018, gap)
            let ember = (1 - smoothstep(0.0, 0.06, gap)) * 0.35
            let rock = 0.08 + 0.10 * Noise.fbm3(x * 6, y * 6, z * 6, 4, 51)
            let hot = Kt.max(crack * (0.75 + 0.25 * Noise.fbm3(x * 10, y * 10, z * 10, 2, 52)), ember)
            let core = crack * crack
            p.rgb(mix(rock * 1.1, 1.0, hot), mix(rock * 0.75, 0.28 + 0.5 * core, hot), mix(rock * 0.7, 0.04 + 0.1 * core, hot))
            p.glow = hot
            p.h = smoothstep(0.0, 0.06, gap) * 0.02 + Noise.fbm3(x * 14, y * 14, z * 14, 2, 53) * 0.004
            p.gloss = 0.3 * (1 - hot)
        case 6: // ice crystal facets
            let pts = c.pts!
            let i = pts.nearest(x, y, z, &c.tmp)
            let cc = pts.pts[i]
            let f = Noise.hash(i, 3, 61)
            let edge = 1 - smoothstep(0.0, 0.016, c.tmp.0 - c.tmp.1)
            p.rgb(mix(0.42, 0.72, f), mix(0.74, 0.92, f), 1)
            p.r = mix(p.r, 1, edge * 0.85); p.g = mix(p.g, 1, edge * 0.85)
            p.normal(mix(x, cc.x, 0.85), mix(y, cc.y, 0.85), mix(z, cc.z, 0.85))
            p.glow = edge * 0.2
        case 7: // watermelon
            let wob = Noise.fbm3(x * 3, y * 3, z * 3, 3, 71) * 2.4
            let s = Kt.sin(lon * 7 + wob * 2.5 + y * 1.5)
            let dark = smoothstep(0.05, 0.35, s)
            let spot = Noise.fbm3(x * 18, y * 18, z * 18, 2, 72)
            p.rgb(mix(0.47, 0.08, dark) + spot * 0.05, mix(0.80, 0.36, dark) + spot * 0.05, mix(0.30, 0.10, dark))
            p.h = spot * 0.003
            p.gloss = 0.8
        case 8: // basketball: pebbled leather + deep channels
            let peb = Noise.value3(x * 70, y * 70, z * 70, 81)
            let curveV = abs(z) - (0.42 + 0.40 * x * x)
            let ch = Kt.max(Kt.max(1 - smoothstep(0.0, 0.022, abs(y)), 1 - smoothstep(0.0, 0.022, abs(x))), 1 - smoothstep(0.0, 0.024, abs(curveV)))
            p.rgb(0.88 - peb * 0.1, 0.42 - peb * 0.06, 0.12)
            p.r = mix(p.r, 0.07, ch); p.g = mix(p.g, 0.05, ch); p.b = mix(p.b, 0.04, ch)
            p.h = peb * 0.0035 - ch * 0.016
            p.gloss = 0.6
        case 9: // tennis: felt + rubber seam
            let fuzz = Noise.fbm3(x * 22, y * 22, z * 22, 3, 91)
            p.rgb(0.80 + 0.12 * fuzz, 0.92 + 0.06 * fuzz, 0.20 + 0.1 * fuzz)
            _ = c.pts!.nearest(x, y, z, &c.tmp)
            let a = angle(c.tmp.0)
            let seam = 1 - smoothstep(0.018, 0.03, a)
            p.r = mix(p.r, 0.97, seam); p.g = mix(p.g, 0.97, seam); p.b = mix(p.b, 0.93, seam)
            p.h = fuzz * 0.004 - seam * 0.008
            p.gloss = seam * 0.6
        case 10: // oak
            let rr = Kt.sqrt(x * x + z * z) * 9 + Noise.fbm3(x * 2, y * 6, z * 2, 3, 101) * 2.5
            let ring = rr - fl(rr)
            let grain = Noise.fbm3(x * 4, y * 60, z * 4, 2, 102)
            let c0 = 0.62 + 0.18 * smoothstep(0.2, 0.8, ring) - 0.15 * smoothstep(0.88, 1, ring) - grain * 0.08
            p.rgb(c0 * 0.94, c0 * 0.66, c0 * 0.40)
            p.h = -smoothstep(0.88, 1, ring) * 0.003 + grain * 0.002
        case 11: // galaxy
            let neb = Noise.fbm3(x * 2.5, y * 2.5, z * 2.5, 5, 111)
            let neb2 = Noise.fbm3(x * 3 + 9, y * 3, z * 3, 4, 112)
            p.rgb(0.04 + 0.6 * smoothstep(0.45, 0.8, neb), 0.02 + 0.18 * smoothstep(0.5, 0.85, neb2), 0.16 + 0.62 * smoothstep(0.4, 0.8, neb2))
            p.glow = smoothstep(0.5, 0.85, neb) * 0.4
            let star = Noise.hash(xx, yy, 113)
            if star > 0.992 { p.rgb(1, 1, 1); p.glow = 1 } else if star > 0.985 { p.rgb(0.8, 0.85, 1); p.glow = 0.6 }
        case 12: // royal gold with engraved filigree
            let band = 1 - smoothstep(0.18, 0.22, abs(lat))
            let pat = abs(Kt.sin(lon * 8 + Kt.sin(lat * 6) * 2) * Kt.cos(lat * 9))
            let pat2 = abs(Kt.sin(lon * 24) * Kt.sin(lat * 24))
            let groove = Kt.max((1 - smoothstep(0.0, 0.09, pat)) * (1 - band), band * (1 - smoothstep(0.0, 0.12, pat2)))
            let c0 = 0.92 + 0.08 * Noise.fbm3(x * 8, y * 8, z * 8, 2, 121)
            p.rgb(1.0 * c0 - groove * 0.35, 0.80 * c0 - groove * 0.32, 0.38 * c0 - groove * 0.2)
            p.h = -groove * 0.006
            p.gloss = 1 - groove * 0.5
        case 13: // camo
            let a = Noise.fbm3(x * 3, y * 3, z * 3, 3, 131)
            let b = Noise.fbm3(x * 4 + 5, y * 4, z * 4, 3, 132)
            if a > 0.58 { p.rgb(0.19, 0.24, 0.11) }
            else if b > 0.55 { p.rgb(0.56, 0.49, 0.32) }
            else if a < 0.40 { p.rgb(0.36, 0.43, 0.20) }
            else { p.rgb(0.43, 0.30, 0.17) }
            p.h = Noise.fbm3(x * 40, y * 40, z * 40, 2, 133) * 0.002
            p.gloss = 0.3
        case 14: // neon grid
            p.rgb(0.04, 0.04, 0.10)
            let gl = abs(Kt.rem(Kt.rem(lon / (PIf / 8), 1) + 1, 1) - 0.5)
            let gt = abs(Kt.rem(Kt.rem(lat / (PIf / 8), 1) + 1, 1) - 0.5)
            let lineLon = smoothstep(0.44, 0.49, gl) * cl
            let lineLat = smoothstep(0.44, 0.49, gt)
            let l = Kt.max(lineLon, lineLat)
            if lineLat > lineLon { p.r = mix(p.r, 1, l); p.g = mix(p.g, 0.2, l); p.b = mix(p.b, 0.9, l) }
            else { p.r = mix(p.r, 0.1, l); p.g = mix(p.g, 0.95, l); p.b = mix(p.b, 1, l) }
            p.glow = l
            p.h = l * 0.005
        case 15: // eight ball
            p.rgb(0.04, 0.04, 0.05)
            if z > 0.905 {
                p.rgb(0.97, 0.97, 0.95)
                let d1 = Kt.sqrt(x * x + (y - 0.085) * (y - 0.085))
                let d2 = Kt.sqrt(x * x + (y + 0.075) * (y + 0.075))
                let ink = Kt.max(1 - smoothstep(0.016, 0.024, abs(d1 - 0.07)), 1 - smoothstep(0.018, 0.026, abs(d2 - 0.085)))
                p.r = mix(p.r, 0.04, ink); p.g = mix(p.g, 0.04, ink); p.b = mix(p.b, 0.05, ink)
            }
        case 16: // volleyball panels
            let ax = abs(x); let ay = abs(y); let az = abs(z)
            let u: Float; let axis: Int
            if ax >= ay && ax >= az { u = x > 0 ? y / ax : z / ax; axis = 0 }
            else if ay >= az { u = y > 0 ? z / ay : x / ay; axis = 1 }
            else { u = z > 0 ? x / az : y / az; axis = 2 }
            let strip = Kt.toInt((u + 1) / 2 * 3).coerceIn(0, 2)
            let col = strip == 1 ? volleyCols[0] : volleyCols[1 + (axis % 2)]
            p.rgb(col.x, col.y, col.z)
            let su = (u + 1) / 2 * 3; let sf = su - fl(su)
            let stripSeam = 1 - smoothstep(0.0, 0.03, Kt.min(sf, 1 - sf))
            let m = Kt.max(ax, Kt.max(ay, az))
            let second: Float
            switch axis { case 0: second = Kt.max(ay, az); case 1: second = Kt.max(ax, az); default: second = Kt.max(ax, ay) }
            let panelSeam = 1 - smoothstep(0.0, 0.02, m - second)
            let seam = Kt.max(stripSeam, panelSeam)
            p.r = mix(p.r, p.r * 0.6, seam); p.g = mix(p.g, p.g * 0.6, seam); p.b = mix(p.b, p.b * 0.6, seam)
            p.h = -seam * 0.01 + Noise.fbm3(x * 30, y * 30, z * 30, 2, 161) * 0.0012
            p.gloss = 0.7 - seam * 0.5
        case 17: // bowling ball
            let t = Noise.fbm3(x * 2.5, y * 2.5, z * 2.5, 5, 171)
            let sw = Kt.sin(x * 4 + t * 12)
            let m = smoothstep(-0.3, 1, sw)
            p.rgb(mix(0.10, 0.55, m), mix(0.02, 0.18, m), mix(0.22, 0.85, m))
            var hole: Float = 0
            for hc in c.holes {
                let a = angle(hc.x * x + hc.y * y + hc.z * z)
                let r: Float = 0.085
                if a < r + 0.02 { hole = Kt.max(hole, 1 - smoothstep(r - 0.01, r + 0.015, a)) }
            }
            if hole > 0 { p.r = mix(p.r, 0.02, hole); p.g = mix(p.g, 0.02, hole); p.b = mix(p.b, 0.03, hole) }
            p.h = -hole * 0.04
            p.gloss = 1 - hole
        case 18: // disco: mirror tiles
            let rows = 30
            let ri = Kt.toInt((lat + PIf / 2) / PIf * Float(rows)).coerceIn(0, rows - 1)
            let latC = (Float(ri) + 0.5) / Float(rows) * PIf - PIf / 2
            let cnt = Swift.max(4, Kt.roundToInt(Float(rows * 2) * Kt.cos(latC)))
            let flv = (lon + PIf) / (2 * PIf) * Float(cnt)
            let ci = Kt.toInt(fl(flv))
            let lonC = (Float(ci) + 0.5) / Float(cnt) * 2 * PIf - PIf
            let fv = (lat + PIf / 2) / PIf * Float(rows) - Float(ri)
            let fu = flv - Float(ci)
            let grout = 1 - smoothstep(0.0, 0.09, Kt.min(Kt.min(fu, 1 - fu), Kt.min(fv, 1 - fv)))
            let tint = 0.82 + 0.18 * Noise.hash(ci, ri, 181)
            p.rgb(tint, tint, tint * 1.02)
            p.r = mix(p.r, 0.12, grout); p.g = mix(p.g, 0.12, grout); p.b = mix(p.b, 0.12, grout)
            let jx = (Noise.hash(ci, ri, 182) - 0.5) * 0.08; let jy = (Noise.hash(ci, ri, 183) - 0.5) * 0.08
            let clc = Kt.cos(latC)
            p.normal(clc * Kt.sin(lonC) + jx, Kt.sin(latC) + jy, clc * Kt.cos(lonC))
            p.gloss = 1 - grout
        case 19: // planet earth
            let land = Noise.fbm3(x * 1.7 + 4, y * 1.7, z * 1.7, 6, 191)
            let coast = smoothstep(0.50, 0.53, land)
            let alt = smoothstep(0.53, 0.75, land)
            let desert = smoothstep(0.45, 0.65, Noise.fbm3(x * 3, y * 3, z * 3, 3, 192)) * (1 - abs(y) * 1.4).coerceIn(0, 1)
            let shallow = smoothstep(0.42, 0.5, land)
            var r = mix(0.04, 0.10, shallow); var g = mix(0.16, 0.45, shallow); var b = mix(0.42, 0.70, shallow)
            let lr = mix(mix(0.22, 0.55, alt), 0.80, desert * (1 - alt))
            let lg = mix(mix(0.48, 0.42, alt), 0.68, desert * (1 - alt))
            let lb = mix(mix(0.16, 0.26, alt), 0.40, desert * (1 - alt))
            r = mix(r, lr, coast); g = mix(g, lg, coast); b = mix(b, lb, coast)
            let ice = smoothstep(0.80, 0.86, abs(y) + (land - 0.5) * 0.2)
            r = mix(r, 0.95, ice); g = mix(g, 0.97, ice); b = mix(b, 1, ice)
            let cloud = smoothstep(0.55, 0.72, Noise.fbm3(x * 3.2 + 7, y * 6, z * 3.2, 5, 193))
            p.rgb(mix(r, 1, cloud * 0.85), mix(g, 1, cloud * 0.85), mix(b, 1, cloud * 0.85))
            p.h = coast * alt * 0.01
            p.gloss = (1 - coast) * (1 - cloud)
        case 20: // moon rock with craters
            var h = Noise.fbm3(x * 6, y * 6, z * 6, 4, 201) * 0.01
            let pts = c.pts!
            let radii = c.radii
            pts.forEachNear(x, y, z) { i, d in
                let r = radii[i]
                let a = angle(d)
                if a < r * 1.4 {
                    let k = a / r
                    h += k < 1 ? -0.03 * r * 4 * (1 - k * k) : 0
                    h += 0.012 * r * 4 * Kt.exp(-Kt.pow((k - 1) / 0.18, 2))
                }
            }
            let g0 = 0.55 + 0.2 * Noise.fbm3(x * 4, y * 4, z * 4, 3, 202) + h * 4
            p.rgb(g0, g0 * 0.98, g0 * 0.95)
            p.h = h
            p.gloss = 0.2
        case 21: // peppermint
            let s = ((lon / (2 * PIf)) * 8 + lat * 1.4)
            let f = s - fl(s)
            let red = smoothstep(0.42, 0.46, f) * (1 - smoothstep(0.92, 0.96, f))
            let center = 1 - smoothstep(0.88, 0.92, abs(Kt.sin(lat)))
            p.rgb(mix(0.99, 0.86, red * center), mix(0.98, 0.08, red * center), mix(0.96, 0.12, red * center))
            p.h = red * center * 0.002
        case 22: // baseball
            let leather = Noise.fbm3(x * 26, y * 26, z * 26, 3, 221)
            p.rgb(0.95 - leather * 0.06, 0.93 - leather * 0.06, 0.86 - leather * 0.05)
            let pts = c.pts!
            let i = pts.nearest(x, y, z, &c.tmp)
            let a = angle(c.tmp.0)
            let t = Float(i) / 420
            let groove = 1 - smoothstep(0.004, 0.012, a)
            let stitchBand = (1 - smoothstep(0.016, 0.024, abs(a - 0.03)))
            let stitch = stitchBand * smoothstep(0.1, 0.5, Kt.sin(t * 2 * PIf * 110))
            p.r = mix(p.r, 0.85, stitch); p.g = mix(p.g, 0.12, stitch); p.b = mix(p.b, 0.12, stitch)
            p.h = leather * 0.002 - groove * 0.008 + stitch * 0.005
            p.gloss = 0.4
        case 23: // pumpkin
            let rib = abs(Kt.cos(lon * 5))
            let groove = 1 - smoothstep(0.0, 0.35, 1 - rib)
            let n0 = Noise.fbm3(x * 10, y * 10, z * 10, 3, 231)
            p.rgb(0.95 - groove * 0.25 + n0 * 0.05, 0.50 - groove * 0.18 + n0 * 0.05, 0.08)
            p.h = -groove * 0.03 + n0 * 0.003
            if lat > 1.36 { let k = smoothstep(1.36, 1.45, lat); p.r = mix(p.r, 0.35, k); p.g = mix(p.g, 0.38, k); p.b = mix(p.b, 0.14, k); p.h += k * 0.04 }
            p.gloss = 0.7
        case 24: // zebra
            let w = Noise.fbm3(x * 2, y * 2, z * 2, 3, 241) * 3
            let s = Kt.sin(lon * 6 + Kt.sin(lat * 4) * 1.2 + w)
            let black = smoothstep(-0.12, 0.12, s)
            let fur = Noise.fbm3(x * 60, y * 8, z * 60, 2, 242)
            p.rgb(mix(0.96, 0.06, black) - fur * 0.05, mix(0.95, 0.06, black) - fur * 0.05, mix(0.92, 0.07, black) - fur * 0.05)
            p.h = fur * 0.003
            p.gloss = 0.3
        case 25: // cheetah
            let fur = Noise.fbm3(x * 60, y * 8, z * 60, 2, 251)
            p.rgb(0.88 - fur * 0.08, 0.66 - fur * 0.08, 0.33 - fur * 0.05)
            _ = c.pts!.nearest(x, y, z, &c.tmp)
            let a = angle(c.tmp.0)
            let wob = a + Noise.fbm3(x * 12, y * 12, z * 12, 2, 252) * 0.03
            let ring = (1 - smoothstep(0.075, 0.09, wob)) * smoothstep(0.035, 0.05, wob)
            let centre = 1 - smoothstep(0.035, 0.05, wob)
            p.r = mix(p.r, 0.62, centre * 0.6); p.g = mix(p.g, 0.40, centre * 0.6); p.b = mix(p.b, 0.18, centre * 0.6)
            p.r = mix(p.r, 0.08, ring); p.g = mix(p.g, 0.06, ring); p.b = mix(p.b, 0.04, ring)
            p.h = fur * 0.003
            p.gloss = 0.3
        case 26, 27: // gems
            let pts = c.pts!
            let i = pts.nearest(x, y, z, &c.tmp)
            let cc = pts.pts[i]
            let f = Noise.hash(i, id, 261)
            let edge = 1 - smoothstep(0.0, 0.014, c.tmp.0 - c.tmp.1)
            if id == 26 { p.rgb(mix(0.28, 0.55, f), mix(0.04, 0.14, f), mix(0.48, 0.85, f)) }
            else { p.rgb(mix(0.55, 0.90, f), mix(0.0, 0.05, f), mix(0.04, 0.14, f)) }
            p.r = mix(p.r, 1, edge * 0.5); p.g = mix(p.g, 0.9, edge * 0.5); p.b = mix(p.b, 1, edge * 0.5)
            p.glow = 0.25 + 0.25 * f + edge * 0.5
            p.normal(mix(x, cc.x, 0.9), mix(y, cc.y, 0.9), mix(z, cc.z, 0.9))
        case 28: // rainbow bands
            let v = (lat / PIf + 0.5) + Kt.sin(lon * 2) * 0.04
            let bands = v * 7
            let fb = bands - fl(bands)
            hsv(fl(bands) / 7 * 0.85, 0.75, 1, p)
            let sep = 1 - smoothstep(0.0, 0.06, Kt.min(fb, 1 - fb))
            p.r = mix(p.r, 1, sep); p.g = mix(p.g, 1, sep); p.b = mix(p.b, 1, sep)
            p.h = -sep * 0.004
        case 29: // riveted steel plates
            let pl = (lat + PIf / 2) / PIf * 6
            let pn = (lon + PIf) / (2 * PIf) * 12
            let flf = pl - fl(pl); let fn = pn - fl(pn)
            let seam = 1 - smoothstep(0.0, 0.03, Kt.min(Kt.min(flf, 1 - flf), Kt.min(fn, 1 - fn) * cl * 2))
            let panel = Noise.hash(Kt.toInt(fl(pn)), Kt.toInt(fl(pl)), 291)
            let brushed = Noise.fbm3(x * 50, y * 3, z * 50, 2, 292)
            let c0 = 0.62 + 0.12 * panel + 0.08 * brushed
            p.rgb(c0, c0 * 1.01, c0 * 1.04)
            var rivet: Float = 0
            for cy: Float in [0.12, 0.88] { for cx: Float in [0.12, 0.88] {
                let dx = (fn - cx) * cl * 2; let dy = flf - cy
                let d = Kt.sqrt(dx * dx + dy * dy)
                rivet = Kt.max(rivet, 1 - smoothstep(0.03, 0.06, d))
            } }
            p.r = mix(p.r, 0.25, seam); p.g = mix(p.g, 0.25, seam); p.b = mix(p.b, 0.27, seam)
            p.h = -seam * 0.008 + rivet * 0.006 + brushed * 0.0006
            p.gloss = 1 - seam
        case 30: // coconut
            let fib = Noise.fbm3(x * 3 + Kt.sin(lon * 40) * 0.02, y * 3, z * 3, 2, 301)
            let strand = Noise.value3(lon * 60, lat * 6, 0.5, 302)
            let c0 = 0.36 + 0.16 * strand + 0.06 * fib
            p.rgb(c0 * 1.1, c0 * 0.72, c0 * 0.45)
            var eye: Float = 0
            for e in coconutEyes {
                eye = Kt.max(eye, 1 - smoothstep(0.05, 0.08, angle(e.x * x + e.y * y + e.z * z)))
            }
            p.r = mix(p.r, 0.12, eye); p.g = mix(p.g, 0.07, eye); p.b = mix(p.b, 0.04, eye)
            p.h = strand * 0.006 - eye * 0.01
            p.gloss = 0.2
        case 31: // ocean wave
            let w = Noise.fbm3(x * 2.5, y * 2.5, z * 2.5, 4, 311)
            let wave = Kt.sin(lon * 6 + w * 7 + lat * 2)
            let crest = smoothstep(0.75, 0.95, wave)
            let depth = smoothstep(-1, 1, wave)
            p.rgb(mix(0.02, 0.15, depth), mix(0.22, 0.65, depth), mix(0.52, 0.82, depth))
            let foam = crest * (0.6 + 0.4 * Noise.fbm3(x * 20, y * 20, z * 20, 2, 312))
            p.r = mix(p.r, 0.96, foam); p.g = mix(p.g, 0.99, foam); p.b = mix(p.b, 1, foam)
            p.h = wave * 0.006
            p.gloss = 1 - foam * 0.6
        default:
            p.rgb(1, 1, 1)
        }
    }

    private static func generate(_ id: Int) -> BallSkin {
        let c = Ctx(id)
        let px = Px()
        let W = BallSkins.W, H = BallSkins.H
        var albedo = [UInt32](repeating: 0, count: W * H)
        var hgt = [Float](repeating: 0, count: W * H)
        var gloss = [Float](repeating: 0, count: W * H)
        var nOver = [Float](repeating: 0, count: W * H * 3)
        var hasN = [Bool](repeating: false, count: W * H)
        for yy in 0..<H {
            let lat = Float(Double.pi / 2 - (Double(yy) + 0.5) / Double(H) * Double.pi)
            let cl = Kt.cos(lat); let sl = Kt.sin(lat)
            for xx in 0..<W {
                let lon = ((Float(xx) + 0.5) / Float(W)) * 2 * PIf - PIf
                let x = cl * Kt.sin(lon); let y = sl; let z = cl * Kt.cos(lon)
                px.reset()
                eval(id, c, x, y, z, lon, lat, xx, yy, px)
                let i = yy * W + xx
                albedo[i] = TextureGen.argb(px.r, px.g, px.b, 1 - px.glow.coerceIn(0, 1))
                hgt[i] = px.h
                gloss[i] = px.gloss
                if px.hasN { hasN[i] = true; nOver[i * 3] = px.nx; nOver[i * 3 + 1] = px.ny; nOver[i * 3 + 2] = px.nz }
            }
        }
        var normal = [UInt32](repeating: 0, count: W * H)
        let dLon = 2 * PIf / Float(W)
        let dLat = PIf / Float(H)
        for yy in 0..<H {
            let lat = Float(Double.pi / 2 - (Double(yy) + 0.5) / Double(H) * Double.pi)
            let cl = Kt.cos(lat); let sl = Kt.sin(lat)
            let yu = Swift.max(0, yy - 1); let yd = Swift.min(H - 1, yy + 1)
            for xx in 0..<W {
                let i = yy * W + xx
                let lon = ((Float(xx) + 0.5) / Float(W)) * 2 * PIf - PIf
                let sx = Kt.sin(lon); let cx = Kt.cos(lon)
                var nx: Float; var ny: Float; var nz: Float
                if hasN[i] {
                    nx = nOver[i * 3]; ny = nOver[i * 3 + 1]; nz = nOver[i * 3 + 2]
                } else {
                    let hl = hgt[yy * W + (xx + W - 1) % W]; let hr = hgt[yy * W + (xx + 1) % W]
                    let hu = hgt[yu * W + xx]; let hd = hgt[yd * W + xx]
                    let dE = (hr - hl) / (2 * dLon * Kt.max(cl, 0.08))
                    let dN = (hu - hd) / (2 * dLat)
                    // east and north tangents
                    let ex = cx; let ey: Float = 0; let ez = -sx
                    let bx = -sl * sx; let by = cl; let bz = -sl * cx
                    nx = cl * sx - (dE * ex + dN * bx)
                    ny = sl - (dE * ey + dN * by)
                    nz = cl * cx - (dE * ez + dN * bz)
                }
                let l = Kt.sqrt(nx * nx + ny * ny + nz * nz)
                normal[i] = TextureGen.argb(nx / l * 0.5 + 0.5, ny / l * 0.5 + 0.5, nz / l * 0.5 + 0.5, gloss[i].coerceIn(0, 1))
            }
        }
        return BallSkin(TexData(W, H, albedo, repeat: true, mipmap: true), TexData(W, H, normal, repeat: true, mipmap: true))
    }

    /// Pre-generates every skin on background threads (results are disk-cached).
    static func warmAll() { for i in 0..<BallCatalog.count { TextureCache.submit { _ = skin(i) } } }

    /// Software-rendered, supersampled thumbnail using the same skin, normal map and material as the 3D
    /// ball. Returns ARGB pixels (not premultiplied), size x size.
    static func thumbnail(_ id: Int, _ size: Int, _ spin: Float = 0.6) -> [UInt32] {
        let sk = skin(id)
        let tex = sk.albedo; let nm = sk.normal
        let def = BallCatalog[id]
        let W = BallSkins.W, H = BallSkins.H
        let ss = 2
        let n = size * ss
        var out = [UInt32](repeating: 0, count: size * size)
        var acc = [Float](repeating: 0, count: size * size * 4)
        let lx0: Float = -0.45; let ly0: Float = 0.65; let lz0: Float = 0.62
        let ll = Kt.sqrt(lx0 * lx0 + ly0 * ly0 + lz0 * lz0)
        let lx = lx0 / ll; let ly = ly0 / ll; let lz = lz0 / ll
        let tint = def.metalTint ?? [1, 1, 1]
        let cs = Kt.cos(spin); let sn = Kt.sin(spin)
        let ct = Kt.cos(0.25); let st = Kt.sin(0.25)
        for j in 0..<n { for i in 0..<n {
            let sx = (Float(i) + 0.5) / Float(n) * 2 - 1
            let sy = 1 - (Float(j) + 0.5) / Float(n) * 2
            let rr = sx * sx + sy * sy
            if rr > 1 { continue }
            let nz = Kt.sqrt(1 - rr)
            // object-space direction: rotate the view around Y (spin) and X (tilt)
            let tx = sx; let ty = sy * ct - nz * st; let tz = sy * st + nz * ct
            let ox = tx * cs + tz * sn
            let oz = -tx * sn + tz * cs
            let oy = ty
            let lon = Kt.atan2(ox, oz)
            let lat = Kt.asin(oy.coerceIn(-1, 1))
            let tu = Kt.toInt((lon + PIf) / (2 * PIf) * Float(W)).coerceIn(0, W - 1)
            let tv = Kt.toInt((PIf / 2 - lat) / PIf * Float(H)).coerceIn(0, H - 1)
            let ti = tv * W + tu
            let c = tex.px[ti]
            let nmc = nm.px[ti]
            // perturbed object normal, back to view space
            let onx = Float((nmc >> 16) & 255) / 127.5 - 1
            let ony = Float((nmc >> 8) & 255) / 127.5 - 1
            let onz = Float(nmc & 255) / 127.5 - 1
            let glossMask = Float((nmc >> 24) & 255) / 255
            let ax = onx * cs - onz * sn
            let az = onx * sn + onz * cs
            let vx = ax; let vy = ony * ct + az * st; let vz = -ony * st + az * ct
            let glow = (1 - Float((c >> 24) & 255) / 255) * def.emissive
            let ar = Float((c >> 16) & 255) / 255; let ag = Float((c >> 8) & 255) / 255; let ab = Float(c & 255) / 255
            let ndl = Kt.max(0, vx * lx + vy * ly + vz * lz)
            let amb = 0.36 + 0.14 * vy
            var r = ar * (amb + ndl * 0.95); var g = ag * (amb + ndl * 0.95); var b = ab * (amb + ndl * 0.95)
            // reflection of the view ray (0,0,-1) about the normal
            let ry = 2 * vz * vy
            let k = clamp01(ry * 0.5 + 0.5)
            let er = mix(0.55, mix(0.85, 0.45, k), smoothstep(0.35, 0.55, k))
            let eg = mix(0.48, mix(0.92, 0.68, k), smoothstep(0.35, 0.55, k))
            let eb = mix(0.36, mix(0.80, 0.98, k), smoothstep(0.35, 0.55, k))
            let fres = def.reflect + (1 - def.reflect) * Kt.pow(1 - Kt.max(vz, 0), 5) * 0.6
            r = mix(r, er * tint[0], fres); g = mix(g, eg * tint[1], fres); b = mix(b, eb * tint[2], fres)
            let hx = lx; let hy = ly; let hz = lz + 1
            let hl = Kt.sqrt(hx * hx + hy * hy + hz * hz)
            let nh = Kt.max(0, (vx * hx + vy * hy + vz * hz) / hl)
            let spec = Kt.pow(nh, def.gloss) * def.spec * glossMask + Kt.pow(nh, 400) * def.clearcoat * 1.5
            let rim = Kt.pow(1 - Kt.max(vz, 0), 3) * (0.12 + def.sheen * 0.35)
            r += spec + glow * ar + rim * 0.9; g += spec + glow * ag + rim; b += spec + glow * ab + rim * 1.05
            let oi = (j / ss) * size + (i / ss)
            let edge = clamp01((1 - Kt.sqrt(rr)) * Float(n) * 0.5)
            acc[oi * 4] += r * edge; acc[oi * 4 + 1] += g * edge; acc[oi * 4 + 2] += b * edge; acc[oi * 4 + 3] += edge
        } }
        let inv = 1 / Float(ss * ss)
        for i in 0..<(size * size) {
            let a = acc[i * 4 + 3] * inv
            if a <= 0 { out[i] = 0; continue }
            let w = 1 / (acc[i * 4 + 3])
            out[i] = TextureGen.argb(acc[i * 4] * w, acc[i * 4 + 1] * w, acc[i * 4 + 2] * w, a)
        }
        return out
    }

    /// iOS convenience: `thumbnail(...)` as a premultiplied CGImage (Android: `Bitmap.createBitmap(px, ...)`).
    static func thumbnailImage(_ id: Int, _ size: Int, _ spin: Float = 0.6) -> CGImage? {
        TexImage.cgImage(thumbnail(id, size, spin), size, size)
    }
}

/// ARGB (non-premultiplied) pixels → CGImage.
enum TexImage {
    static func cgImage(_ argb: [UInt32], _ w: Int, _ h: Int) -> CGImage? {
        // premultiply; a little-endian 32-bit ARGB word is B,G,R,A in memory = BGRA premultipliedFirst
        var pm = [UInt32](repeating: 0, count: w * h)
        for i in 0..<min(argb.count, w * h) {
            let c = argb[i]
            let a = (c >> 24) & 255
            if a == 0 { continue }
            if a == 255 { pm[i] = c; continue }
            let r = ((c >> 16) & 255) * a / 255, g = ((c >> 8) & 255) * a / 255, b = (c & 255) * a / 255
            pm[i] = (a << 24) | (r << 16) | (g << 8) | b
        }
        let data = pm.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
