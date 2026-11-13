import Foundation
import GameKit

// Port of Kotlin `engine/TextureGen.kt`. Float maths keep the Kotlin operation order and the
// transcendental functions go through Double (Kt.*) like the JVM, so the pixels match Android.

/// CPU-side texture data. Pixels are ARGB, not premultiplied.
final class TexData {
    let w: Int
    let h: Int
    let px: [UInt32]
    let `repeat`: Bool
    let mipmap: Bool

    init(_ w: Int, _ h: Int, _ px: [UInt32], repeat rep: Bool = true, mipmap: Bool = true) {
        self.w = w; self.h = h; self.px = px; self.repeat = rep; self.mipmap = mipmap
    }
}

/// All the world textures, generated procedurally so the app ships no image assets.
enum TextureGen {
    // Kotlin's file-level `clamp01`, `smoothstep`, `mix`, `argb` helpers (kept inside the namespace so they
    // never clash with other modules' globals).
    @inline(__always) static func clamp01(_ v: Float) -> Float { v < 0 ? 0 : (v > 1 ? 1 : v) }
    @inline(__always) static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t)
    }
    @inline(__always) static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    @inline(__always) static func argb(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> UInt32 {
        let ai = UInt32(truncatingIfNeeded: Kt.toInt(clamp01(a) * 255 + 0.5))
        let ri = UInt32(truncatingIfNeeded: Kt.toInt(clamp01(r) * 255 + 0.5))
        let gi = UInt32(truncatingIfNeeded: Kt.toInt(clamp01(g) * 255 + 0.5))
        let bi = UInt32(truncatingIfNeeded: Kt.toInt(clamp01(b) * 255 + 0.5))
        return (ai << 24) | (ri << 16) | (gi << 8) | bi
    }

    /// Two weathered plank variants stacked vertically (top half / bottom half).
    static func planks() -> TexData {
        let w = 512; let h = 256
        var px = [UInt32](repeating: 0, count: w * h)
        let nus: [Float] = [0.09, 0.59]
        let nvs: [Float] = [0.28, 0.72]
        for y in 0..<h {
            let variant = y / 128
            let vy = Float(y % 128) / 128
            for x in 0..<w {
                let u = Float(x) / Float(w)
                let seed = 11 + variant * 101
                let warp = Noise.fbm(u, vy, 4, 3, seed + 5) * 2.2
                let grain = Kt.sin((vy * 26 + warp * 3.5 + Noise.fbm(u, vy, 2, 2, seed) * 2) * 3.14159)
                let fine = Noise.fbm(u, vy * 0.25, 64, 2, seed + 9)
                var base: Float = 0.80 - 0.07 * grain * grain - 0.10 * fine + 0.06 * Noise.fbm(u, vy, 8, 3, seed + 2)
                // weathering streaks along the length
                base -= 0.12 * smoothstep(0.62, 0.85, Noise.fbm(u * 0.5, vy, 16, 2, seed + 3))
                // dark edges of the board
                let edge = Kt.min(vy, 1 - vy)
                base *= 0.62 + 0.38 * smoothstep(0.0, 0.10, edge)
                // knots with a dark ring
                let k = Noise.fbm(u, vy, 6, 2, seed + 21)
                base -= 0.20 * smoothstep(0.72, 0.80, k) + 0.08 * (1 - smoothstep(0, 0.02, abs(k - 0.70)))
                // fine cracks along the grain
                base -= 0.10 * (1 - smoothstep(0.0, 0.012, abs(Noise.fbm(u * 0.6, vy, 12, 2, seed + 31) - 0.5)))
                    * smoothstep(0.3, 0.6, Noise.fbm(u, vy, 4, 2, seed + 32))
                var r = base * 0.98; var g = base * 0.94; var b = base * 0.80
                // pairs of rusty nail heads every metre along the board
                for nu in nus { for nv in nvs {
                    let du = (u - nu) * 4; let dvn = vy - nv
                    let d = Kt.sqrt(du * du + dvn * dvn)
                    if d < 0.07 {
                        let k2 = 1 - smoothstep(0.035, 0.07, d)
                        let hl = smoothstep(0.03, 0.0, Kt.sqrt((du + 0.015) * (du + 0.015) + (dvn + 0.015) * (dvn + 0.015)))
                        r = mix(r, 0.30 + hl * 0.35, k2); g = mix(g, 0.24 + hl * 0.3, k2); b = mix(b, 0.20 + hl * 0.25, k2)
                    }
                } }
                // moss patches, stronger near the board edges
                let moss = Noise.fbm(u, vy, 6, 4, seed + 40) + (0.12 - edge) * 0.9
                let mossAmt = smoothstep(0.55, 0.70, moss) * (0.75 + 0.25 * fine)
                r = mix(r, 0.36 + 0.1 * fine, mossAmt)
                g = mix(g, 0.55 + 0.12 * fine, mossAmt)
                b = mix(b, 0.18, mossAmt)
                px[y * w + x] = argb(r, g, b)
            }
        }
        return TexData(w, h, px)
    }

    static func darkWood() -> TexData {
        let n = 256
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let warp = Noise.fbm(u, v, 4, 3, 77) * 3
            let grain = Kt.sin((u * 18 + warp) * 3.14159)
            var c: Float = 0.55 - 0.10 * grain * grain - 0.12 * Noise.fbm(u * 0.3, v, 32, 2, 78)
            c *= 0.85 + 0.15 * Noise.fbm(u, v, 8, 3, 79)
            var r = c * 0.86; var g = c * 0.70; var b = c * 0.52
            let moss = smoothstep(0.6, 0.75, Noise.fbm(u, v, 5, 4, 80))
            r = mix(r, 0.30, moss * 0.8); g = mix(g, 0.45, moss * 0.8); b = mix(b, 0.16, moss * 0.8)
            px[y * n + x] = argb(r, g, b)
        } }
        return TexData(n, n, px)
    }

    /// Light weathered wood for painted props; tinted by vertex colour.
    static func paint() -> TexData {
        let n = 256
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let warp = Noise.fbm(u, v, 4, 3, 181) * 3
            let grain = Kt.sin((u * 22 + warp) * 3.14159)
            let c: Float = 0.92 - 0.06 * grain * grain - 0.06 * Noise.fbm(u * 0.3, v, 32, 2, 182)
            // chipped paint showing darker wood
            let chip = smoothstep(0.66, 0.72, Noise.fbm(u, v, 6, 4, 183))
            let r = mix(c, 0.55, chip); let g = mix(c, 0.42, chip); let b = mix(c, 0.30, chip)
            px[y * n + x] = argb(r, g, b)
        } }
        return TexData(n, n, px)
    }

    static func rock() -> TexData {
        let n = 256
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let f = Noise.fbm(u, v, 4, 5, 91)
            let crack = 1 - smoothstep(0.0, 0.04, abs(Noise.fbm(u, v, 6, 3, 92) - 0.5))
            let c: Float = 0.48 + 0.35 * (f - 0.5) - 0.15 * crack
            let r = c * 0.95; let g = c * 0.97; let b = c * 0.88
            let moss = smoothstep(0.55, 0.7, Noise.fbm(u, v, 3, 4, 93))
            px[y * n + x] = argb(mix(r, 0.34, moss * 0.7), mix(g, 0.48, moss * 0.7), mix(b, 0.2, moss * 0.7))
        } }
        return TexData(n, n, px)
    }

    static func trunk() -> TexData {
        let w = 128; let h = 256
        var px = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let u = Float(x) / Float(w); let v = Float(y) / Float(h)
            let ring = Kt.rem(v * 24 + Noise.fbm(u, v, 4, 2, 101) * 0.6, 1)
            let ringShade = 0.72 + 0.28 * smoothstep(0.0, 0.35, ring) - 0.25 * smoothstep(0.85, 1, ring)
            let fib = Noise.fbm(u, v * 0.2, 32, 2, 102)
            let c = ringShade * (0.75 + 0.25 * fib)
            px[y * w + x] = argb(c * 0.62, c * 0.53, c * 0.40)
        } }
        return TexData(w, h, px)
    }

    /// Palm frond with alpha: rib along U, many slender leaflets angled towards the tip.
    static func frond() -> TexData {
        let w = 512; let h = 128
        var px = [UInt32](repeating: 0, count: w * h)
        let leaflets: Float = 46
        for y in 0..<h { for x in 0..<w {
            let u = Float(x) / Float(w); let v = Float(y) / Float(h)
            let side: Float = v < 0.5 ? -1 : 1
            let dv = abs(v - 0.5) * 2
            let half = Kt.pow(Kt.sin(u * 3.14159), 0.55) * (0.98 - 0.2 * u)
            let lf = u * leaflets + dv * 6.5
            let idx = Kt.toInt(lf.rounded(.down))
            let f = lf - Float(idx)
            let width = 0.70 - 0.25 * dv
            let inLeaf = dv < half && f < width && u > 0.015 && dv > 0.03
            let rib = dv < 0.045 && u < 0.985
            var a: Float = (inLeaf || rib) ? 1 : 0
            // ragged, slightly split tips
            if inLeaf && dv > half * 0.82 && Noise.hash(idx, Kt.toInt(side * 3), 7) > 0.45 { a = 0 }
            let var0 = Noise.hash(idx, side > 0 ? 1 : 2, 11)
            let shade = 0.82 + 0.18 * Noise.fbm(u, v, 16, 2, 111)
            var r = mix(0.16, 0.46, u) * shade
            var g = mix(0.38, 0.64, u) * shade
            var b = mix(0.08, 0.16, u) * shade
            if inLeaf {
                let center = 1 - abs(f / width - 0.5) * 2
                // leaflet midrib highlight and darker edges
                let mid = smoothstep(0.75, 1, center)
                r = r * (0.78 + 0.22 * center) + mid * 0.06
                g = g * (0.80 + 0.20 * center) + mid * 0.08
                r *= 0.9 + 0.2 * var0; g *= 0.92 + 0.16 * var0
                // dry yellowing tips on a few leaflets
                let dry = smoothstep(0.75, 1, dv / half) * smoothstep(0.6, 0.9, var0)
                r = mix(r, 0.62, dry * 0.6); g = mix(g, 0.56, dry * 0.6); b = mix(b, 0.20, dry * 0.6)
            }
            if rib { r = 0.58; g = 0.56; b = 0.30 }
            px[y * w + x] = argb(r, g, b, a)
        } }
        return TexData(w, h, px, repeat: false)
    }

    /// Soft broken foam ring for where the lagoon laps against posts, rocks and islands.
    static func foam() -> TexData {
        let n = 128
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let dx = (Float(x) + 0.5) / Float(n) - 0.5; let dy = (Float(y) + 0.5) / Float(n) - 0.5
            let d = Kt.sqrt(dx * dx + dy * dy) * 2
            let ang = Kt.atan2(dy, dx) / 6.2832 + 0.5
            let brk = Noise.fbm(ang, d * 0.5, 8, 3, 171)
            let ring = smoothstep(0.35, 0.62, d) * (1 - smoothstep(0.66, 1, d))
            let inner = (1 - smoothstep(0.2, 0.5, d)) * 0.25
            let a = (ring * smoothstep(0.35, 0.65, brk) + inner * brk) * (1 - smoothstep(0.92, 1, d))
            px[y * n + x] = argb(1, 1, 1, a)
        } }
        return TexData(n, n, px, repeat: false)
    }

    static func sand() -> TexData {
        let n = 128
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let f = Noise.fbm(u, v, 8, 4, 121)
            let grass = smoothstep(0.5, 0.62, Noise.fbm(u, v, 3, 3, 122))
            let c = 0.8 + 0.2 * f
            px[y * n + x] = argb(mix(0.92 * c, 0.42 * c, grass), mix(0.84 * c, 0.58 * c, grass), mix(0.62 * c, 0.22 * c, grass))
        } }
        return TexData(n, n, px)
    }

    /// Tangent-space water normal map, xy in rg, up in b.
    static func waterNormals() -> TexData {
        let n = 256
        var hgt = [Float](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            hgt[y * n + x] = Noise.fbm(u, v, 6, 4, 131) + 0.5 * Noise.fbm(u, v, 16, 2, 132)
        } }
        var px = [UInt32](repeating: 0, count: n * n)
        let k: Float = 6
        for y in 0..<n { for x in 0..<n {
            let l = hgt[y * n + (x + n - 1) % n]; let r = hgt[y * n + (x + 1) % n]
            let d = hgt[((y + n - 1) % n) * n + x]; let uu = hgt[((y + 1) % n) * n + x]
            var nx = (l - r) * k; var ny = (d - uu) * k; var nz: Float = 1
            let len = Kt.sqrt(nx * nx + ny * ny + nz * nz); nx /= len; ny /= len; nz /= len
            px[y * n + x] = argb(nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5)
        } }
        return TexData(n, n, px)
    }

    static func clouds() -> TexData {
        let w = 512; let h = 256
        var px = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let u = Float(x) / Float(w); let v = Float(y) / Float(h)
            let f = Noise.fbm(u, v, 4, 6, 141, 0.55)
            let a = smoothstep(0.48, 0.78, f)
            let shade = 0.82 + 0.18 * smoothstep(0.5, 0.9, Noise.fbm(u, v, 8, 3, 142))
            px[y * w + x] = argb(shade, shade, shade, a)
        } }
        return TexData(w, h, px)
    }

    static func metal() -> TexData {
        let n = 128
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let brushed = Noise.fbm(u * 0.1, v, 64, 2, 151)
            let rust = smoothstep(0.6, 0.75, Noise.fbm(u, v, 4, 4, 152))
            let c = 0.62 + 0.18 * brushed
            px[y * n + x] = argb(mix(c, 0.55, rust), mix(c, 0.32, rust), mix(c * 1.03, 0.18, rust))
        } }
        return TexData(n, n, px)
    }

    static func checker() -> TexData {
        let w = 128; let h = 32
        var px = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let on = ((x / 8) + (y / 8)) % 2 == 0
            let c: Float = on ? 0.96 : 0.10
            px[y * w + x] = argb(c, c, c)
        } }
        return TexData(w, h, px, mipmap: true)
    }

    /// Booster chevrons; scrolled in the shader along V.
    static func booster() -> TexData {
        let n = 128
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let u = Float(x) / Float(n); let v = Float(y) / Float(n)
            let cv = Kt.rem((v + abs(u - 0.5) * 0.9) * 2, 1)
            let chevron = smoothstep(0.0, 0.06, cv) * (1 - smoothstep(0.42, 0.5, cv))
            let border = smoothstep(0.42, 0.48, abs(u - 0.5))
            let r = mix(0.95, 1.0, chevron); let g = mix(0.35, 0.92, chevron); let b = mix(0.08, 0.25, chevron)
            px[y * n + x] = argb(mix(r, 0.2, border), mix(g, 0.12, border), mix(b, 0.05, border), 1)
        } }
        return TexData(n, n, px)
    }

    static func bouncePad() -> TexData {
        let n = 128
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let dx = Float(x) / Float(n) - 0.5; let dy = Float(y) / Float(n) - 0.5
            let d = Kt.sqrt(dx * dx + dy * dy) * 2
            let ring = Kt.rem(d * 4, 1) < 0.5
            let a = 1 - smoothstep(0.92, 1, d)
            px[y * n + x] = ring ? argb(0.95, 0.2, 0.25, a) : argb(1, 0.95, 0.85, a)
        } }
        return TexData(n, n, px, repeat: false)
    }

    static func blob() -> TexData {
        let n = 64
        var px = [UInt32](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n {
            let dx = (Float(x) + 0.5) / Float(n) - 0.5; let dy = (Float(y) + 0.5) / Float(n) - 0.5
            let d = Kt.sqrt(dx * dx + dy * dy) * 2
            let a = Kt.exp(-d * d * 3.2) * (1 - smoothstep(0.85, 1, d))
            px[y * n + x] = argb(1, 1, 1, a)
        } }
        return TexData(n, n, px, repeat: false)
    }

    static func white() -> TexData { TexData(4, 4, [UInt32](repeating: 0xFFFF_FFFF, count: 16), repeat: true, mipmap: false) }
}
