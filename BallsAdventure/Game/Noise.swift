import Foundation
import GameKit

// Port of Kotlin `engine/Noise.kt` (Noise + Rng). Everything here is bit-exact with the JVM:
// 32-bit wrapping Int maths, Float maths in the same operation order, 64-bit xorshift with wrapping.
// Used by the level generator (Rng) and by the renderer (LevelMesh, TextureGen, BallSkins, Effects, Camera).

/// Small deterministic noise helpers used by the procedural texture and level generators.
enum Noise {
    @inline(__always)
    private static func ushr(_ h: Int32, _ n: Int32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: h) >> UInt32(n))
    }

    /// Kotlin `hash(x: Int, y: Int, seed: Int)`: integer hash to [0, 1].
    @inline(__always)
    static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Float {
        var h = Int32(truncatingIfNeeded: x) &* 374761393
            &+ Int32(truncatingIfNeeded: y) &* 668265263
            &+ Int32(truncatingIfNeeded: seed) &* 1274126177
        h = (h ^ ushr(h, 13)) &* 1274126177
        h = h ^ ushr(h, 16)
        return Float(h & 0x7fffffff) / INT_MAX_F
    }

    /// `2147483647f` (rounds to 2^31 as a Float, exactly like the Kotlin literal).
    private static let INT_MAX_F = Float(bitPattern: 0x4F00_0000)

    @inline(__always)
    private static func smooth(_ t: Float) -> Float { t * t * (3 - 2 * t) }

    /// Tileable value noise. [period] is the lattice period in cells; coordinates are in cells.
    static func value(_ x: Float, _ y: Float, _ period: Int, _ seed: Int) -> Float {
        let fx = x.rounded(.down)
        let fy = y.rounded(.down)
        let ix = Kt.toInt(fx)
        let iy = Kt.toInt(fy)
        let tx = smooth(x - fx)
        let ty = smooth(y - fy)
        let x0 = Kt.mod(ix, period)
        let y0 = Kt.mod(iy, period)
        let x1 = (x0 + 1) % period
        let y1 = (y0 + 1) % period
        let a = hash(x0, y0, seed)
        let b = hash(x1, y0, seed)
        let c = hash(x0, y1, seed)
        let d = hash(x1, y1, seed)
        let ab = a + (b - a) * tx
        let cd = c + (d - c) * tx
        return ab + (cd - ab) * ty
    }

    /// Tileable fractal noise in [0,1]. u,v in [0,1) texture space.
    static func fbm(_ u: Float, _ v: Float, _ basePeriod: Int, _ octaves: Int, _ seed: Int, _ gain: Float = 0.5) -> Float {
        var sum: Float = 0
        var amp: Float = 1
        var norm: Float = 0
        var p = basePeriod
        var o = 0
        while o < octaves {
            sum += value(u * Float(p), v * Float(p), p, seed + o * 31) * amp
            norm += amp
            amp *= gain
            p = Kt.imul(p, 2)
            o += 1
        }
        return sum / norm
    }

    /// Non-tiling 1D noise in [-1,1].
    static func n1(_ x: Float, _ seed: Int) -> Float {
        let fx = x.rounded(.down)
        let i = Kt.toInt(fx)
        let t = smooth(x - fx)
        let a = hash(i, 0, seed)
        let b = hash(i + 1, 0, seed)
        return (a + (b - a) * t) * 2 - 1
    }

    @inline(__always)
    private static func h3(_ a: Int, _ b: Int, _ c: Int, _ seed: Int) -> Float {
        // hash() truncates to 32 bits, which equals Kotlin's wrapping Int maths.
        hash(a &+ c &* 7919, b &- c &* 104729, seed &+ c &* 13)
    }

    /// 3D value noise (non tiling) for sphere textures.
    static func value3(_ x: Float, _ y: Float, _ z: Float, _ seed: Int) -> Float {
        let fx = x.rounded(.down); let fy = y.rounded(.down); let fz = z.rounded(.down)
        let ix = Kt.toInt(fx); let iy = Kt.toInt(fy); let iz = Kt.toInt(fz)
        let tx = smooth(x - fx); let ty = smooth(y - fy); let tz = smooth(z - fz)
        let c000 = h3(ix, iy, iz, seed); let c100 = h3(ix + 1, iy, iz, seed)
        let c010 = h3(ix, iy + 1, iz, seed); let c110 = h3(ix + 1, iy + 1, iz, seed)
        let c001 = h3(ix, iy, iz + 1, seed); let c101 = h3(ix + 1, iy, iz + 1, seed)
        let c011 = h3(ix, iy + 1, iz + 1, seed); let c111 = h3(ix + 1, iy + 1, iz + 1, seed)
        let x00 = c000 + (c100 - c000) * tx
        let x10 = c010 + (c110 - c010) * tx
        let x01 = c001 + (c101 - c001) * tx
        let x11 = c011 + (c111 - c011) * tx
        let y0 = x00 + (x10 - x00) * ty
        let y1 = x01 + (x11 - x01) * ty
        return y0 + (y1 - y0) * tz
    }

    static func fbm3(_ x: Float, _ y: Float, _ z: Float, _ octaves: Int, _ seed: Int) -> Float {
        var sum: Float = 0; var amp: Float = 1; var norm: Float = 0; var f: Float = 1
        var o = 0
        while o < octaves {
            sum += value3(x * f, y * f, z * f, seed + o * 17) * amp
            norm += amp; amp *= 0.5; f *= 2
            o += 1
        }
        return sum / norm
    }

    static func len(_ x: Float, _ y: Float, _ z: Float) -> Float { Kt.sqrt(x * x + y * y + z * z) }
}

/// Deterministic, fast PRNG (xorshift) so levels are identical on every device.
/// Kotlin `Rng(seed: Long)`; Long wrap-around and `ushr` are done on the UInt64 bit pattern.
final class Rng {
    private var s: UInt64

    init(_ seed: Int64) {
        s = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : UInt64(bitPattern: seed &* -7046029254386353131)
    }

    /// Convenience for Int seeds (Swift `Int` is 64-bit, so this equals the Kotlin Long seed).
    convenience init(_ seed: Int) { self.init(Int64(seed)) }

    @inline(__always)
    func nextLong() -> Int64 {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Int64(bitPattern: s)
    }

    /// Uniform Float in [0, 1) with 24 random bits.
    @inline(__always)
    func next() -> Float { Float(UInt64(bitPattern: nextLong()) >> 40) / 16_777_216 }

    @inline(__always)
    func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }

    @inline(__always)
    func int(_ n: Int) -> Int { Int((UInt64(bitPattern: nextLong()) >> 33) % UInt64(n.magnitude)) }

    @inline(__always)
    func chance(_ p: Float) -> Bool { next() < p }

    @inline(__always)
    func sign() -> Float { next() < 0.5 ? -1 : 1 }
}
