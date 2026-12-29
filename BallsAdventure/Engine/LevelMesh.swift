import Foundation
import simd
import GameKit

// Port of Kotlin `engine/LevelMesh.kt`. The RNG call order is identical to Android, so every level gets the
// same planks, islands, palms, rocks and props as on Android.

enum Mat: Int, CaseIterable { case PLANK, WOOD, METAL, ROCK, TRUNK, FROND, SAND, CHECKER, WHITE, BOOSTER, BOUNCE, PAINT, GLOW, FOAM }

final class Chunk {
    let s0: Float
    let s1: Float
    let parts: [Mat: MeshData]
    init(_ s0: Float, _ s1: Float, _ parts: [Mat: MeshData]) { self.s0 = s0; self.s1 = s1; self.parts = parts }
}

/// A moving object: [update] writes its model matrix and returns false when hidden.
final class DynObj {
    let data: MeshData
    let mat: Mat
    let s: Float
    let uvScroll: ((Float) -> Float)?
    let update: (Float, inout simd_float4x4) -> Bool
    init(_ data: MeshData, _ mat: Mat, _ s: Float, _ uvScroll: ((Float) -> Float)?, _ update: @escaping (Float, inout simd_float4x4) -> Bool) {
        self.data = data; self.mat = mat; self.s = s; self.uvScroll = uvScroll; self.update = update
    }
}

final class LevelGeometry {
    let level: Level
    let chunks: [Chunk]
    let dyn: [DynObj]
    /// GPU copy, built on the loader thread (Android builds it on the GL thread in installGeometry).
    var gpu: AnyObject?
    init(_ level: Level, _ chunks: [Chunk], _ dyn: [DynObj]) { self.level = level; self.chunks = chunks; self.dyn = dyn }
}

/// Builds all static and dynamic geometry for a level on a background thread.
final class LevelMesh {
    private let level: Level
    private let tr: Track
    private let rng: Rng
    private var builders: [Mat: MeshBuilder] = [:]
    private var dyn: [DynObj] = []
    private var spans = [Float](repeating: 0, count: 16)
    private static let PIf = Float(Double.pi)

    init(_ level: Level) {
        self.level = level
        tr = level.track
        rng = Rng(Int64(level.number) * 31 + 7)
    }

    @inline(__always) private func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float { TextureGen.smoothstep(a, b, x) }
    @inline(__always) private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    @inline(__always) private func sin(_ x: Float) -> Float { Kt.sin(x) }
    @inline(__always) private func cos(_ x: Float) -> Float { Kt.cos(x) }
    @inline(__always) private func sqrt(_ x: Float) -> Float { Kt.sqrt(x) }

    private func mb(_ m: Mat) -> MeshBuilder {
        if let b = builders[m] { return b }
        let b = MeshBuilder(2048)
        builders[m] = b
        return b
    }

    func build() -> LevelGeometry {
        var chunks = [Chunk]()
        var i = 0
        let pieces = level.pieces
        while i < pieces.count {
            let start = pieces[i].s0
            var j = i
            while j < pieces.count && pieces[j].s1 - start < 36 { j += 1 }
            if j == i { j = i + 1 }
            let end = pieces[Swift.min(j, pieces.count) - 1].s1
            builders.removeAll()
            for k in i..<Swift.min(j, pieces.count) { buildPiece(pieces[k]) }
            scenery(start, end)
            var parts = [Mat: MeshData]()
            for (m, b) in builders where !b.isEmpty { parts[m] = b.build() }
            chunks.append(Chunk(start, end, parts))
            i = j
        }
        builders.removeAll()
        let g = LevelGeometry(level, chunks, dyn)
        dyn = []
        return g
    }

    // ---- frames -------------------------------------------------------------------------------

    /// Local frame at s: X = right, Y = up, Z = backward.
    static func frame(_ tr: Track, _ s: Float, _ yOffset: Float = 0) -> simd_float4x4 {
        let yaw = tr.yaw(s)
        let c = Kt.cos(yaw), sn = Kt.sin(yaw)
        return simd_float4x4(columns: (SIMD4(c, 0, sn, 0), SIMD4(0, 1, 0, 0), SIMD4(-sn, 0, c, 0),
                                       SIMD4(tr.x(s), tr.y(s) + yOffset, tr.z(s), 1)))
    }

    private func frame(_ s: Float, _ yOffset: Float = 0) -> simd_float4x4 { LevelMesh.frame(tr, s, yOffset) }

    @discardableResult
    private func atFrame(_ b: MeshBuilder, _ s: Float, _ u: Float = 0, _ y: Float = 0) -> MeshBuilder {
        b.m = frame(s); b.translate(u, y, 0); return b
    }

    /// Box between two world points with width w (horizontal) and height h.
    private func beam(_ b: MeshBuilder, _ ax: Float, _ ay: Float, _ az: Float, _ bx: Float, _ by: Float, _ bz: Float, _ w: Float, _ h: Float) {
        var zx = bx - ax, zy = by - ay, zz = bz - az
        let len = sqrt(zx * zx + zy * zy + zz * zz)
        if len < 1e-4 { return }
        zx /= len; zy /= len; zz /= len
        // x = up x z
        var xx = zz; let xy: Float = 0; var xz = -zx
        var xl = sqrt(xx * xx + xz * xz)
        if xl < 1e-3 { xx = 1; xz = 0; xl = 1 }
        xx /= xl; xz /= xl
        // y = z x x
        let yx = zy * xz - zz * xy
        let yy = zz * xx - zx * xz
        let yz = zx * xy - zy * xx
        b.basis((ax + bx) / 2, (ay + by) / 2, (az + bz) / 2, xx, xy, xz, yx, yy, yz, zx, zy, zz)
        b.box(w / 2, h / 2, len / 2, 0, 0, 0.25, len * 0.5)
    }

    private func post(_ b: MeshBuilder, _ x: Float, _ y0: Float, _ z: Float, _ y1: Float, _ r: Float) {
        b.identity().translate(x, 0, z)
        b.cylinder(r, r * 0.9, y0, y1, 6, caps: false, vRepeat: (y1 - y0) * 0.5)
    }

    private func worldAt(_ s: Float, _ u: Float, _ dy: Float = 0) -> SIMD3<Float> {
        var p = tr.world(s, u); p.y += dy; return p
    }

    // ---- deck ---------------------------------------------------------------------------------

    private func buildPiece(_ p: Piece) {
        planks(p)
        frameAndPosts(p)
        if p.rails { rails(p) }
        if p is StartPiece { arch(p.s0 + 7.5, p.width, false) }
        else if let f = p as? FinishPiece { arch(f.gateS, f.width, true); flags(f.gateS, f.width) }
        else if let c = p as? CheckpointPiece { checkpoint(c) }
        else if let b = p as? BoosterPiece { boosterPad(b) }
        else if let b = p as? BouncePiece { bouncePad(b) }
        else if let t = p as? TiltPiece { tilt(t) }
        else if let m = p as? MovingPiece { moving(m) }
        else if let c = p as? ConveyorPiece { conveyor(c) }
        else if let m = p as? MalletPiece { mallet(m) }
        else if let s = p as? SweeperPiece { sweeper(s) }
        else if let pu = p as? PusherPiece { pusher(pu) }
        else if let b = p as? BarrelPiece { barrels(b) }
        else if let c = p as? CollapsePiece { collapse(c) }
        // Android 1.1 pieces
        else if let j = p as? JumpPadPiece { jumpPad(j) }
        else if let i = p as? IcePiece { ice(i) }
        else if let d = p as? DunePiece { dunes(d) }
        else if let l = p as? LanternPiece { lanternBridge(l) }
        else if let g = p as? GumdropPiece { gumdrops(g) }
    }

    private let plankStep: Float = 0.32

    private func planks(_ p: Piece) {
        let b = mb(.PLANK)
        var s = p.s0 + plankStep * 0.5
        let half = p is HalfPipePiece
        while s < p.s1 {
            let n = p.spans(s, &spans)
            var k = 0
            while k < n {
                let u0 = spans[k], u1 = spans[k + 1]
                if half {
                    let segs = 12
                    for q in 0..<segs {
                        let a = u0 + (u1 - u0) * Float(q) / Float(segs)
                        let c = u0 + (u1 - u0) * Float(q + 1) / Float(segs)
                        plank(b, p, s, a, c)
                    }
                } else { plank(b, p, s, u0, u1) }
                k += 2
            }
            s += plankStep
        }
    }

    private func plank(_ b: MeshBuilder, _ p: Piece, _ s: Float, _ u0: Float, _ u1: Float) {
        let yaw = tr.yaw(s)
        let slope = tr.slope(s) + p.deckSlope(s)
        let fx = sin(yaw), fz = -cos(yaw)
        let rx = cos(yaw), rz = sin(yaw)
        // tangent with slope
        var tx = fx, ty = slope, tz = fz
        let tl = sqrt(tx * tx + ty * ty + tz * tz); tx /= tl; ty /= tl; tz /= tl
        let s0v = p.surface(s, u0, 0); let h0: Float = s0v.isNaN ? 0 : s0v
        let s1v = p.surface(s, u1, 0); let h1: Float = s1v.isNaN ? 0 : s1v
        // X axis across the plank including cross-slope (half pipe)
        let du = u1 - u0
        let dh = h1 - h0
        let xl = sqrt(du * du + dh * dh)
        let xx = rx * du / xl, xy = dh / xl, xz = rz * du / xl
        // Y = X x T  (keeps it pointing up)
        var yx = xy * tz - xz * ty
        var yy = xz * tx - xx * tz
        var yz = xx * ty - xy * tx
        if yy < 0 { yx = -yx; yy = -yy; yz = -yz }
        let um = (u0 + u1) * 0.5
        let hm = (h0 + h1) * 0.5
        let jitter = (rng.next() - 0.5) * 0.012
        let cx = tr.x(s) + rx * um
        let cz = tr.z(s) + rz * um
        let cy = tr.y(s) + hm - 0.035 + jitter
        let tint = 0.86 + rng.next() * 0.2
        b.color(tint, tint * (0.97 + rng.next() * 0.05), tint * 0.96)
        // small yaw jitter: rotate around Y by a tiny angle via mixing X and Z
        let jy = (rng.next() - 0.5) * 0.03
        let zx = -tx, zy = -ty, zz = -tz
        let ax = xx + zx * jy, az = xz + zz * jy
        b.basis(cx, cy, cz, ax, xy, az, yx, yy, yz, zx - xx * jy, zy, zz - xz * jy)
        let variant: Float = rng.next() < 0.5 ? 0 : 0.5
        let uo = rng.next() * 0.5
        b.bevelBox(xl * 0.5, 0.035, 0.135, 0.014, uo, variant + 0.02, uo + xl * 0.5, variant + 0.48, bottom: false)
    }

    private func frameAllowed(_ p: Piece, _ s: Float) -> Bool {
        if p is TiltPiece { return false }
        if let m = p as? MovingPiece { return s <= m.m0 || s >= m.m1 }
        return p.hasDeck(s) || p is ConveyorPiece || p is CollapsePiece
    }

    private func frameAndPosts(_ p: Piece) {
        let wood = mb(.WOOD)
        wood.color(0.95, 0.95, 0.95)
        let step: Float = abs(tr.curvature(p.s0 + p.len * 0.5)) > 0.03 ? 1.5 : 2.5
        var s = p.s0
        while s < p.s1 - 0.01 {
            let e = Kt.min(s + step, p.s1)
            if frameAllowed(p, s) && frameAllowed(p, e) {
                for u in beamEdges(p, s) {
                    let a = worldAt(s, u, -0.12)
                    let c = worldAt(e, u, -0.12)
                    beam(wood, a.x, a.y, a.z, c.x, c.y, c.z, 0.13, 0.12)
                }
            }
            s = e
        }
        // vertical supports into the lagoon
        var ps = p.s0 + 2.5
        while ps < p.s1 - 0.5 {
            if frameAllowed(p, ps) { supportsAt(p, ps) }
            ps += 5
        }
        if let t = p as? TiltPiece {
            // central pivot pylons
            for ss in [t.s0 + 0.6, t.s1 - 0.6] {
                let c = worldAt(ss, 0)
                post(wood, c.x, -1, c.z, c.y - 0.1, 0.16)
            }
        }
        if let mp = p as? MovingPiece {
            for ss in [mp.m0 + 0.6, mp.m1 - 0.6] {
                let a = worldAt(ss, -mp.width * 0.5 - 0.2, -0.35)
                let c = worldAt(ss, mp.width * 0.5 + 0.2, -0.35)
                let m = mb(.METAL); m.color(0.9, 0.9, 0.9)
                beam(m, a.x, a.y, a.z, c.x, c.y, c.z, 0.12, 0.1)
                let l = worldAt(ss, -mp.width * 0.5 - 0.2)
                post(wood, l.x, -1, l.z, l.y - 0.3, 0.1)
                let r = worldAt(ss, mp.width * 0.5 + 0.2)
                post(wood, r.x, -1, r.z, r.y - 0.3, 0.1)
            }
        }
    }

    private func beamEdges(_ p: Piece, _ s: Float) -> [Float] {
        if let sp = p as? SplitPiece {
            if s >= sp.e0 && s <= sp.e1 {
                return [-sp.width * 0.5 + 0.12, -sp.width * 0.5 + sp.laneW - 0.12, sp.width * 0.5 - sp.laneW + 0.12, sp.width * 0.5 - 0.12]
            }
            return [-sp.width * 0.5 + 0.12, sp.width * 0.5 - 0.12]
        }
        if let hp = p as? HalfPipePiece { return [-hp.flat * 0.5, hp.flat * 0.5] }
        let it: [Float] = [-p.width * 0.5 + 0.15, 0, p.width * 0.5 - 0.15]
        return p.width < 3.4 ? [it[0], it[2]] : it
    }

    private func supportsAt(_ p: Piece, _ s: Float) {
        let wood = mb(.WOOD)
        wood.color(0.92, 0.9, 0.86)
        let hw = p.width * 0.5 - 0.15
        let y = tr.y(s)
        let l = worldAt(s, -hw)
        let r = worldAt(s, hw)
        let top = y - 0.16
        post(wood, l.x, -1.2, l.z, top, 0.11)
        post(wood, r.x, -1.2, r.z, top, 0.11)
        let cross = y - 0.55
        beam(wood, l.x, cross, l.z, r.x, cross, r.z, 0.09, 0.13)
        if y > 2.2 {
            let lowY = Kt.max(0.5, y - 2.8)
            beam(wood, l.x, top - 0.3, l.z, r.x, lowY, r.z, 0.07, 0.09)
            beam(wood, r.x, top - 0.3, r.z, l.x, lowY, l.z, 0.07, 0.09)
            beam(wood, l.x, lowY, l.z, r.x, lowY, r.z, 0.07, 0.1)
        }
        foamRing(l.x, l.z, 0.6)
        foamRing(r.x, r.z, 0.6)
    }

    private func foamRing(_ x: Float, _ z: Float, _ radius: Float) {
        let f = mb(.FOAM)
        f.color(1, 1, 1, 0.9)
        f.identity()
        let a = f.vert(x - radius, 0.03, z - radius, 0, 1, 0, 0, 0)
        let b = f.vert(x + radius, 0.03, z - radius, 0, 1, 0, 1, 0)
        let c = f.vert(x + radius, 0.03, z + radius, 0, 1, 0, 1, 1)
        let d = f.vert(x - radius, 0.03, z + radius, 0, 1, 0, 0, 1)
        f.quad(a, d, c, b)
    }

    private func rails(_ p: Piece) {
        let wood = mb(.WOOD)
        wood.color(1, 0.97, 0.92)
        let step: Float = 1.6
        var s = p.s0 + 0.3
        let sides: [Float] = [-1, 1]
        var prevL: SIMD3<Float>? = nil
        var prevR: SIMD3<Float>? = nil
        while s <= p.s1 {
            if !p.hasDeck(s) { prevL = nil; prevR = nil; s += step; continue }
            for side in sides {
                let u = side * (p.halfWidth(s) + 0.02)
                let base = worldAt(s, u)
                post(wood, base.x, base.y - 0.12, base.z, base.y + 0.58, 0.045)
                let top = SIMD3<Float>(base.x, base.y + 0.58, base.z)
                let prev = side < 0 ? prevL : prevR
                if let prev = prev {
                    beam(wood, prev.x, prev.y, prev.z, top.x, top.y, top.z, 0.08, 0.07)
                    beam(wood, prev.x, prev.y - 0.28, prev.z, top.x, top.y - 0.28, top.z, 0.05, 0.05)
                }
                if side < 0 { prevL = top } else { prevR = top }
            }
            s += step
        }
    }

    private func arch(_ s: Float, _ width: Float, _ finish: Bool) {
        let wood = mb(.WOOD)
        wood.color(1.05, 1, 0.95)
        let hw = width * 0.5 + 0.35
        let l = worldAt(s, -hw)
        let r = worldAt(s, hw)
        let h: Float = finish ? 3.6 : 4.6
        for pp in [l, r] {
            post(wood, pp.x, -1, pp.z, pp.y + h + 0.3, 0.21)
            foamRing(pp.x, pp.z, 0.8)
        }
        beam(wood, l.x, l.y + h, l.z, r.x, r.y + h, r.z, 0.32, 0.32)
        for side: Float in [-1, 1] {
            let a = worldAt(s, side * hw, h - 1.0)
            let b = worldAt(s, side * (hw - 0.9), h)
            beam(wood, a.x, a.y, a.z, b.x, b.y, b.z, 0.1, 0.1)
        }
        lantern(s, -hw, h - 0.2)
        lantern(s, hw, h - 0.2)
        if finish {
            beam(wood, l.x, l.y + h - 0.75, l.z, r.x, r.y + h - 0.75, r.z, 0.18, 0.16)
            let ban = mb(.CHECKER)
            ban.color(1, 1, 1)
            atFrame(ban, s, 0, h - 0.38)
            ban.box(hw - 0.25, 0.28, 0.04, 0, 0, 4, 1)
            balloons(s, -hw, h + 0.4)
            balloons(s, hw, h + 0.4)
        } else {
            let leaves = mb(.WHITE)
            for i in 0...14 {
                let u = -hw + 0.2 + Float(i) * (2 * hw - 0.4) / 14
                let sag = 0.4 * (1 - ((u / hw) * (u / hw)))
                leaves.color(0.28 + 0.1 * Float(i % 2), 0.60 + 0.06 * Float(i % 3), 0.20)
                atFrame(leaves, s, u, h - 0.22 - sag)
                leaves.sphere(0.15, 7, 5)
                if i % 3 == 1 {
                    leaves.color(1, 0.42 + 0.3 * Float(i % 2), 0.4)
                    atFrame(leaves, s, u, h - 0.38 - sag)
                    leaves.sphere(0.08, 6, 4)
                }
            }
        }
    }

    private func lantern(_ s: Float, _ u: Float, _ y: Float) {
        let metal = mb(.METAL); metal.color(0.35, 0.3, 0.25)
        atFrame(metal, s, u, y + 0.32); metal.cylinder(0.16, 0.04, 0, 0.14, 8)
        atFrame(metal, s, u, y - 0.1); metal.cylinder(0.14, 0.14, 0, 0.04, 8)
        let glow = mb(.GLOW); glow.color(1, 0.78, 0.35)
        atFrame(glow, s, u, y); glow.cylinder(0.11, 0.11, -0.07, 0.32, 8)
    }

    private func balloons(_ s: Float, _ u: Float, _ y: Float) {
        let w = mb(.WHITE)
        let cols: [SIMD3<Float>] = [SIMD3(1, 0.3, 0.3), SIMD3(1, 0.85, 0.2), SIMD3(0.3, 0.7, 1)]
        for i in 0..<3 {
            let du = Float(i - 1) * 0.35
            let c = cols[i]
            w.color(c.x, c.y, c.z, 0.8)
            atFrame(w, s, u + du, y + 0.5 + Float(i % 2) * 0.3).scale(1, 1.18, 1)
            w.sphere(0.26, 10, 8)
            w.color(0.9, 0.9, 0.9, 0.9)
            atFrame(w, s, u + du * 0.5, y)
            w.cylinder(0.008, 0.008, 0, 0.3 + Float(i % 2) * 0.3, 3, caps: false)
        }
    }

    /// Waving cloth flag (sway weight grows away from the pole).
    private func flag(_ s: Float, _ u: Float, _ y: Float, _ dir: Float, _ cr: Float, _ cg: Float, _ cb: Float, _ wdt: Float = 0.8, _ hgt: Float = 0.5) {
        let b = mb(.WHITE)
        atFrame(b, s, u, y)
        let nx = 6, ny = 3
        let base = b.vertexCount
        for j in 0...ny { for i in 0...nx {
            let t = Float(i) / Float(nx)
            b.color(cr, cg, cb, 1 - t * 0.35)
            b.vert(dir * t * wdt, -Float(j) / Float(ny) * hgt, 0, 0, 0, 1, t, Float(j) / Float(ny))
        } }
        for j in 0..<ny { for i in 0..<nx {
            let a0 = base + j * (nx + 1) + i
            b.quad(a0, a0 + nx + 1, a0 + nx + 2, a0 + 1)
        } }
    }

    private func flags(_ s: Float, _ width: Float) {
        let w = mb(.WHITE)
        let colors: [SIMD3<Float>] = [SIMD3(0.95, 0.25, 0.2), SIMD3(1, 0.8, 0.15), SIMD3(0.2, 0.55, 0.95), SIMD3(0.3, 0.8, 0.35)]
        for i in 0..<4 {
            let side: Float = i % 2 == 0 ? -1 : 1
            let ss = s + 4 + Float(i / 2) * 5
            let u = side * (width * 0.5 + 0.25)
            let base = worldAt(ss, u)
            w.color(0.9, 0.9, 0.88)
            post(w, base.x, base.y - 0.2, base.z, base.y + 2.7, 0.04)
            w.color(1, 0.85, 0.3); atFrame(w, ss, u, 2.72); w.sphere(0.07, 6, 4)
            flag(ss, u, 2.6, side, colors[i].x, colors[i].y, colors[i].z)
        }
    }

    private func checkpoint(_ p: CheckpointPiece) {
        let w = mb(.WHITE)
        for side: Float in [-1, 1] {
            let u = side * (p.width * 0.5 + 0.2)
            let base = worldAt(p.flagS, u)
            w.color(0.92, 0.9, 0.85)
            post(w, base.x, base.y - 0.2, base.z, base.y + 2.4, 0.05)
            flag(p.flagS, u, 2.3, -side, 0.3, 0.85, 0.35, 0.9, 0.55)
            let g = mb(.GLOW); g.color(0.5, 1, 0.6)
            atFrame(g, p.flagS, u, 2.5); g.sphere(0.11, 8, 6)
        }
    }

    private func boosterPad(_ p: BoosterPiece) {
        let b = mb(.BOOSTER)
        b.color(1, 1, 1)
        let n = 6
        let hw = p.padW * 0.5
        var prevL = -1, prevR = -1
        b.identity()
        for i in 0...n {
            let s = p.padS0 + (p.padS1 - p.padS0) * Float(i) / Float(n)
            let l = worldAt(s, -hw, 0.012)
            let li = b.vert(l.x, l.y, l.z, 0, 1, 0, 0, Float(i) / Float(n) * 1.2)
            let r = worldAt(s, hw, 0.012)
            let ri = b.vert(r.x, r.y, r.z, 0, 1, 0, 1, Float(i) / Float(n) * 1.2)
            if prevL >= 0 { b.quad(prevL, prevR, ri, li) }
            prevL = li; prevR = ri
        }
        let g = mb(.GLOW)
        g.color(1, 0.75, 0.2)
        let mid = (p.padS0 + p.padS1) * 0.5
        for side: Float in [-1, 1] {
            atFrame(g, mid, side * (hw + 0.08), 0.03)
            g.box(0.035, 0.03, (p.padS1 - p.padS0) * 0.5)
        }
    }

    private func bouncePad(_ p: BouncePiece) {
        let b = mb(.BOUNCE)
        let c = (p.padS0 + p.padS1) * 0.5
        b.color(1, 1, 1)
        atFrame(b, c, 0, 0.05)
        b.box(0.9, 0.05, p.padLen * 0.5)
        let m = mb(.METAL); m.color(1, 1, 1)
        atFrame(m, c, 0, 0.0)
        m.bevelBox(1.02, 0.05, p.padLen * 0.5 + 0.12, 0.03)
        for sx: Float in [-0.9, 0.9] { for sz in [-p.padLen * 0.5, p.padLen * 0.5] {
            atFrame(m, c + sz, sx, 0.05); m.cylinder(0.04, 0.04, 0, 0.03, 6)
        } }
        let g = mb(.GLOW); g.color(1, 0.35, 0.3)
        for side: Float in [-1, 1] { atFrame(g, c, side * 1.05, 0.05); g.box(0.03, 0.03, p.padLen * 0.5) }
    }

    // ---- dynamic obstacles ----------------------------------------------------------------------

    private static func deg(_ rad: Float) -> Float { Float(Double(rad * 180) / Double.pi) }

    private func tilt(_ p: TiltPiece) {
        let mid = (p.s0 + p.s1) * 0.5
        let pb = MeshBuilder(1024)
        let wb = MeshBuilder(256)
        var z = -(p.s1 - p.s0) * 0.5 + plankStep * 0.5
        while z < (p.s1 - p.s0) * 0.5 {
            let tint = 0.86 + rng.next() * 0.2
            pb.color(tint, tint, tint * 0.96)
            pb.identity().translate(0, -0.035, -z)
            let variant: Float = rng.next() < 0.5 ? 0 : 0.5
            pb.bevelBox(p.width * 0.5, 0.035, 0.135, 0.014, 0, variant + 0.02, p.width * 0.5, variant + 0.48, bottom: false)
            z += plankStep
        }
        wb.color(1, 1, 1)
        for u in [-p.width * 0.5 + 0.15, 0, p.width * 0.5 - 0.15] {
            wb.identity().translate(u, -0.13, 0)
            wb.box(0.07, 0.06, (p.s1 - p.s0) * 0.5)
        }
        wb.color(1.1, 1, 0.9)
        wb.identity().translate(0, -0.28, 0).rotate(90, 1, 0, 0)
        wb.cylinder(0.16, 0.16, -(p.s1 - p.s0) * 0.5, (p.s1 - p.s0) * 0.5, 10, vRepeat: 2)
        let base = frame(mid)
        let upd: (Float, inout simd_float4x4) -> Bool = { t, m in
            Matrix.rotateM(&m, base, LevelMesh.deg(p.angle(t)), 0, 0, 1); return true
        }
        dyn.append(DynObj(pb.build(), .PLANK, mid, nil, upd))
        dyn.append(DynObj(wb.build(), .WOOD, mid, nil, upd))
    }

    private func moving(_ p: MovingPiece) {
        let mid = (p.m0 + p.m1) * 0.5
        let len = p.m1 - p.m0
        let pb = MeshBuilder(512)
        var z = -len * 0.5 + plankStep * 0.5
        while z < len * 0.5 {
            let tint = 0.86 + rng.next() * 0.2
            pb.color(tint, tint, tint * 0.96)
            pb.identity().translate(0, -0.035, -z)
            let variant: Float = rng.next() < 0.5 ? 0 : 0.5
            pb.bevelBox(p.platW * 0.5, 0.035, 0.135, 0.014, 0, variant + 0.02, p.platW * 0.5, variant + 0.48, bottom: false)
            z += plankStep
        }
        let wb = MeshBuilder(128)
        for u in [-p.platW * 0.5 + 0.1, p.platW * 0.5 - 0.1] {
            wb.identity().translate(u, -0.12, 0); wb.box(0.07, 0.06, len * 0.5)
        }
        let base = frame(mid)
        let upd: (Float, inout simd_float4x4) -> Bool = { t, m in Matrix.translateM(&m, base, p.offset(t), 0, 0); return true }
        dyn.append(DynObj(pb.build(), .PLANK, mid, nil, upd))
        dyn.append(DynObj(wb.build(), .WOOD, mid, nil, upd))
    }

    private func conveyor(_ p: ConveyorPiece) {
        let mid = (p.c0 + p.c1) * 0.5
        let len = p.c1 - p.c0
        let lb = MeshBuilder(1024)
        let r: Float = 0.16
        let count = Kt.toInt(p.width / (r * 2.05))
        let total = Float(count) * r * 2.05
        for i in 0..<count {
            let u = -total * 0.5 + r * 1.025 + Float(i) * r * 2.05
            let tint = 0.85 + rng.next() * 0.15
            lb.color(tint, tint * 0.95, tint * 0.9)
            lb.identity().translate(u, -r, 0).rotate(90, 1, 0, 0)
            lb.cylinder(r, r, -len * 0.5, len * 0.5, 10, caps: true, vRepeat: len * 0.4)
        }
        let base = frame(mid)
        dyn.append(DynObj(lb.build(), .WOOD, mid, { t in t * p.dir * p.strength * 0.35 }) { _, m in m = base; return true })
    }

    private func mallet(_ p: MalletPiece) {
        let wood = mb(.WOOD)
        wood.color(1.05, 1, 0.95)
        let hw = p.width * 0.5 + 0.4
        let top = p.pivotH + 0.15
        // square gantry posts with knee braces
        let yb = -1 - tr.y(p.pivotS), yt = top + 0.2
        for side: Float in [-1, 1] {
            atFrame(wood, p.pivotS, side * hw, (yb + yt) * 0.5)
            wood.bevelBox(0.17, (yt - yb) * 0.5, 0.17, 0.03, 0, 0, 0.25, (yt - yb) * 0.5)
            let a = worldAt(p.pivotS, side * hw, top - 1.1)
            let b = worldAt(p.pivotS, side * (hw - 1.0), top + 0.05)
            beam(wood, a.x, a.y, a.z, b.x, b.y, b.z, 0.12, 0.12)
            let f = worldAt(p.pivotS, side * hw)
            foamRing(f.x, f.z, 0.75)
        }
        atFrame(wood, p.pivotS, 0, top + 0.12)
        wood.bevelBox(hw + 0.3, 0.17, 0.2, 0.04, 0, 0, 2, 0.25)
        // iron axle through the pivot
        let metal = mb(.METAL); metal.color(0.75, 0.74, 0.72)
        atFrame(metal, p.pivotS, 0, p.pivotH).rotate(90, 0, 0, 1)
        metal.cylinder(0.06, 0.06, -hw, hw, 10)
        for side: Float in [-1, 1] {
            atFrame(metal, p.pivotS, side * (hw - 0.2), p.pivotH).rotate(90, 0, 0, 1); metal.cylinder(0.11, 0.11, -0.05, 0.05, 12)
        }

        // swinging part, pivot at origin, hangs along -Y, head axis along Z
        let wb = MeshBuilder(1024)
        wb.color(1.15, 1.05, 0.95)
        wb.identity().cylinder(0.075, 0.09, -p.arm + 0.2, 0, 10, caps: false, vRepeat: 2)
        // leather grip near the head
        wb.color(0.42, 0.24, 0.13)
        wb.identity().cylinder(0.1, 0.1, -p.arm + 0.35, -p.arm + 1.0, 10, caps: true, vRepeat: 3)
        // head: turned barrel shape with chamfered ends
        wb.color(1.25, 1.08, 0.92)
        let hl = p.headHalf
        let headR = p.headR
        let PIf = LevelMesh.PIf
        wb.identity().translate(0, -p.arm, 0).rotate(90, 0, 1, 0)
        wb.lathe(-hl, hl, 14, 20, false, { t in
            let e = Swift.min(t, 1 - t)
            return headR * (e < 0.06 ? 0.86 + 0.14 * (e / 0.06) : 1 - 0.02 * Kt.sin(t * PIf))
        })
        for z in [-hl, hl] {
            wb.identity().translate(0, -p.arm, z).rotate(z > 0 ? 90 : -90, 1, 0, 0)
            wb.disc(p.headR * 0.86, 0, 20, true)
        }
        let mbld = MeshBuilder(512)
        mbld.color(0.78, 0.76, 0.72)
        for z in [-hl * 0.72, hl * 0.72, -hl * 0.18, hl * 0.18] {
            let big = abs(z) > hl * 0.5
            mbld.identity().translate(0, -p.arm, z).rotate(90, 0, 1, 0)
            mbld.lathe(-(big ? 0.06 : 0.035), big ? 0.06 : 0.035, 1, 20, false, { _ in headR + 0.025 })
        }
        // collar where the handle meets the head and the pivot hub
        mbld.identity().translate(0, -p.arm + p.headR - 0.02, 0)
        mbld.cylinder(0.13, 0.11, 0, 0.12, 10)
        mbld.identity().rotate(90, 0, 0, 1)
        mbld.cylinder(0.13, 0.13, -0.16, 0.16, 12)
        let base = frame(p.pivotS, p.pivotH)
        let upd: (Float, inout simd_float4x4) -> Bool = { t, m in Matrix.rotateM(&m, base, LevelMesh.deg(p.angle(t)), 0, 0, 1); return true }
        dyn.append(DynObj(wb.build(), .WOOD, p.pivotS, nil, upd))
        dyn.append(DynObj(mbld.build(), .METAL, p.pivotS, nil, upd))
    }

    private func sweeper(_ p: SweeperPiece) {
        let metal = mb(.METAL)
        metal.color(0.85, 0.85, 0.85)
        let c = worldAt(p.centerS, 0)
        post(metal, c.x, -1, c.z, c.y + 0.95, p.postR)
        // gear hub
        metal.identity().translate(c.x, c.y + 0.95, c.z)
        metal.cylinder(0.32, 0.32, 0, 0.12, 16)
        for i in 0..<12 {
            let a = Float(i) * 30
            metal.identity().translate(c.x, c.y + 1.01, c.z).rotate(a, 0, 1, 0).translate(0.35, 0, 0)
            metal.box(0.05, 0.06, 0.045)
        }
        metal.identity().translate(c.x, c.y + 1.07, c.z)
        metal.cylinder(0.2, 0.04, 0, 0.22, 10)
        foamRing(c.x, c.z, 0.7)
        let bb = MeshBuilder(1024)
        let segs = 8
        let segLen = p.barLen * 2 / Float(segs)
        for i in 0..<segs {
            if i % 2 == 0 { bb.color(0.95, 0.22, 0.15) } else { bb.color(0.98, 0.96, 0.92) }
            bb.identity().translate(-p.barLen + segLen * (Float(i) + 0.5), Phys.R, 0)
            bb.bevelBox(segLen * 0.5, 0.13, 0.12, 0.025, 0, 0, 1, 0.25)
        }
        let ends = MeshBuilder(256)
        ends.color(0.18, 0.18, 0.2)
        for sx: Float in [-1, 1] { ends.identity().translate(sx * (p.barLen + 0.05), Phys.R, 0).scale(1, 1, 1.1); ends.sphere(0.17, 10, 8) }
        ends.color(0.8, 0.8, 0.8)
        ends.identity().translate(0, Phys.R, 0); ends.cylinder(0.24, 0.24, -0.16, 0.16, 14)
        let base = frame(p.centerS)
        let upd: (Float, inout simd_float4x4) -> Bool = { t, m in
            Matrix.rotateM(&m, base, Float((Double.pi / 2 - Double(p.angle(t))) * 180.0 / Double.pi), 0, 1, 0); return true
        }
        dyn.append(DynObj(bb.build(), .PAINT, p.centerS, nil, upd))
        dyn.append(DynObj(ends.build(), .METAL, p.centerS, nil, upd))
    }

    private func pusher(_ p: PusherPiece) {
        for i in p.blocks.indices {
            let bs = p.blocks[i][0]
            let side = p.blocks[i][1]
            let hu = p.halfU, hs = p.halfS, hy: Float = 0.42
            // crate body, darker frame, X braces, iron corners and a hazard stripe on the pushing face
            let bb = MeshBuilder(1024)
            bb.color(1.0, 0.78, 0.52)
            bb.identity().translate(0, hy, 0)
            bb.bevelBox(hu, hy, hs, 0.03, 0, 0, 1, 1)
            let fr = MeshBuilder(1024)
            fr.color(0.62, 0.42, 0.26)
            let e: Float = 0.05
            for sx: Float in [-1, 1] { for sz: Float in [-1, 1] {
                fr.identity().translate(sx * (hu - e * 0.5), hy, sz * (hs - e * 0.5)); fr.box(e, hy + 0.01, e)
                fr.identity().translate(sx * (hu - e * 0.5), hy * 2 - e * 0.5, 0); fr.box(e, e, hs + 0.01)
                fr.identity().translate(sx * (hu - e * 0.5), e * 0.5, 0); fr.box(e, e, hs + 0.01)
                fr.identity().translate(0, sx > 0 ? hy * 2 - e * 0.5 : e * 0.5, sz * (hs - e * 0.5)); fr.box(hu + 0.01, e, e)
            } }
            let diag = sqrt(hu * hu * 4 + hy * hy * 4) * 0.5
            let ang = Float(Double(Kt.atan2(hy * 2, hu * 2) * 180) / Double.pi)
            for sz: Float in [-1, 1] { for d: Float in [1, -1] {
                fr.identity().translate(0, hy, sz * (hs + 0.012)).rotate(ang * d, 0, 0, 1); fr.box(diag - 0.05, 0.035, 0.012)
            } }
            let stripe = MeshBuilder(256)
            for k in 0..<6 {
                if k % 2 == 0 { stripe.color(1, 0.82, 0.1) } else { stripe.color(0.12, 0.12, 0.12) }
                stripe.identity().translate(-side * (hu + 0.012), hy * 2 * (Float(k) + 0.5) / 6, 0)
                stripe.box(0.012, hy / 6, hs * 0.9)
            }
            let mb2 = MeshBuilder(256)
            mb2.color(0.75, 0.74, 0.72)
            for sx: Float in [-1, 1] { for sy: Float in [0, 1] { for sz: Float in [-1, 1] {
                mb2.identity().translate(sx * (hu - 0.04), 0.04 + sy * (hy * 2 - 0.08), sz * (hs - 0.04)); mb2.box(0.06, 0.06, 0.06)
            } } }
            // piston rod back into the housing
            mb2.identity().translate(side * hu, hy, 0).rotate(90, 0, 0, 1)
            mb2.cylinder(0.07, 0.07, -side * 0 - 1.8 * (side > 0 ? 1 : 0), 1.8 * (side < 0 ? 1 : 0), 8)
            let base = frame(bs)
            let upd: (Float, inout simd_float4x4) -> Bool = { t, m in Matrix.translateM(&m, base, p.offset(i, t), 0, 0); return true }
            dyn.append(DynObj(bb.build(), .PAINT, bs, nil, upd))
            dyn.append(DynObj(fr.build(), .WOOD, bs, nil, upd))
            dyn.append(DynObj(stripe.build(), .PAINT, bs, nil, upd))
            dyn.append(DynObj(mb2.build(), .METAL, bs, nil, upd))
            // side housing where the block rests
            let wood = mb(.WOOD)
            wood.color(0.85, 0.8, 0.75)
            let hu0 = side * (p.width * 0.5 + p.halfU + 0.15)
            atFrame(wood, bs, hu0, -0.08)
            wood.bevelBox(p.halfU + 0.2, 0.07, p.halfS + 0.3, 0.02)
            for sz: Float in [-1, 1] {
                atFrame(wood, bs + sz * (p.halfS + 0.25), hu0, 0.5)
                wood.bevelBox(p.halfU + 0.2, 0.05, 0.05, 0.015)
            }
            for sx: Float in [-1, 1] {
                let pl = worldAt(bs, hu0 + sx * (p.halfU + 0.1))
                post(wood, pl.x, -1, pl.z, pl.y + 0.55, 0.09)
                foamRing(pl.x, pl.z, 0.5)
            }
        }
    }

    private func barrels(_ p: BarrelPiece) {
        let palette: [SIMD3<Float>] = [SIMD3(0.92, 0.22, 0.16), SIMD3(1, 0.62, 0.12), SIMD3(0.25, 0.68, 0.28), SIMD3(0.22, 0.48, 0.9)]
        let r0 = p.barrelR, hl = p.halfLen
        let PIf = LevelMesh.PIf
        let variants: [(MeshData, MeshData)] = palette.indices.map { ci in
            let c = palette[ci]
            let bb = MeshBuilder(1024)
            bb.color(c.x, c.y, c.z)
            let staveRng = Rng(Int64(ci) * 13 + 5)
            let shades = (0..<16).map { _ in 0.84 + staveRng.next() * 0.2 }
            bb.identity().lathe(-hl, hl, 8, 16, true, { t in r0 * (0.83 + 0.17 * Kt.sin(t * PIf)) }, { shades[$0] })
            bb.color(c.x * 0.75, c.y * 0.75, c.z * 0.75)
            for sx: Float in [-1, 1] {
                bb.identity().translate(sx * (hl - 0.01), 0, 0).rotate(sx > 0 ? -90 : 90, 0, 0, 1); bb.disc(r0 * 0.83, 0, 16, true)
            }
            let rings = MeshBuilder(512)
            rings.color(0.45, 0.44, 0.46)
            for t: Float in [0.1, 0.33, 0.67, 0.9] {
                let rr = r0 * (0.83 + 0.17 * Kt.sin(t * PIf)) + 0.012
                let x = -hl + 2 * hl * t
                rings.identity().lathe(x - 0.03, x + 0.03, 1, 16, false, { _ in rr })
            }
            return (bb.build(), rings.build())
        }
        let tr = self.tr
        for i in 0..<p.count {
            let v = variants[i % variants.count]
            let upd: (Float, inout simd_float4x4) -> Bool = { t, m in
                let s = p.barrelS(i, t)
                if s < p.s0 - 0.3 || s > p.s1 + 0.6 { return false }
                let tmpM = LevelMesh.frame(tr, s)
                var drop: Float = 0
                if s < p.s0 + 0.4 { drop = (p.s0 + 0.4 - s) * 3 }
                Matrix.translateM(&m, tmpM, p.lanes[i], p.barrelR + 0.02 - drop, 0)
                let roll = (s / p.barrelR) * 57.29578
                Matrix.rotateM(&m, -roll, 1, 0, 0)
                if s > p.s1 { let k = (1 - (s - p.s1) / 0.6).coerceIn(0.05, 1); Matrix.scaleM(&m, k, k, k) }
                return true
            }
            dyn.append(DynObj(v.0, .PAINT, (p.s0 + p.s1) / 2, nil, upd))
            dyn.append(DynObj(v.1, .METAL, (p.s0 + p.s1) / 2, nil, upd))
        }
        // barrel shed at the far end
        let wood = mb(.WOOD)
        wood.color(0.95, 0.9, 0.85)
        let hw = p.width * 0.5 + 0.25
        let l = worldAt(p.s1 - 0.2, -hw), r = worldAt(p.s1 - 0.2, hw)
        post(wood, l.x, -1, l.z, l.y + 1.9, 0.13)
        post(wood, r.x, -1, r.z, r.y + 1.9, 0.13)
        beam(wood, l.x, l.y + 1.8, l.z, r.x, r.y + 1.8, r.z, 0.28, 0.24)
        let roof = mb(.PAINT); roof.color(0.8, 0.25, 0.18)
        atFrame(roof, p.s1 + 0.4, 0, 2.15).rotate(-12, 1, 0, 0)
        roof.bevelBox(hw + 0.3, 0.05, 1.0, 0.02, 0, 0, 2, 1)
        foamRing(l.x, l.z, 0.6); foamRing(r.x, r.z, 0.6)
    }

    private func collapse(_ p: CollapsePiece) {
        let pd = MeshBuilder(64)
        pd.color(0.95, 0.88, 0.8)
        pd.identity().translate(0, -0.035, 0)
        pd.box(p.width * 0.5, 0.035, 0.135, 0.1, 0.02, 0.1 + p.width * 0.5, 0.48)
        let data = pd.build()
        for i in 0..<p.count {
            let s = p.plankS(i)
            let base = frame(s)
            let spin = (Noise.hash(i, level.number, 3) - 0.5) * 120
            dyn.append(DynObj(data, .PLANK, s, nil) { _, m in
                let d = p.drop(i)
                if d > 3 { return false }
                let shake: Float = (p.dropStart[i] >= 0 && d == 0) ? Kt.sin(p.time * 60) * 0.015 : 0
                Matrix.translateM(&m, base, shake, -0.5 * 9 * d * d, 0)
                if d > 0 { Matrix.rotateM(&m, spin * d, 1, 0, 0.3) }
                return true
            })
        }
    }

    // ---- Android 1.1 world obstacles --------------------------------------------------------------

    private func jumpPad(_ p: JumpPadPiece) {
        let b = mb(.BOUNCE)
        let c = (p.padS0 + p.padS1) * 0.5
        let hw = p.padW * 0.5
        b.color(1, 1, 1)
        atFrame(b, c, 0, 0.05)
        b.box(hw, 0.05, JumpPadPiece.PAD_LEN * 0.5)
        let m = mb(.METAL); m.color(1, 1, 1)
        atFrame(m, c, 0, 0.0)
        m.bevelBox(hw + 0.12, 0.05, JumpPadPiece.PAD_LEN * 0.5 + 0.12, 0.03)
        // glowing chevrons pointing over the gap
        let g = mb(.GLOW); g.color(0.4, 1, 0.55)
        for k in 0..<2 {
            let ss = p.padS0 + 0.3 + Float(k) * 0.5
            for side: Float in [-1, 1] {
                atFrame(g, ss, side * hw * 0.45, 0.11).rotate(side * 35, 0, 1, 0)
                g.box(hw * 0.5, 0.012, 0.05)
            }
        }
        for side: Float in [-1, 1] { atFrame(g, c, side * (hw + 0.16), 0.05); g.box(0.03, 0.03, JumpPadPiece.PAD_LEN * 0.5) }
    }

    private func ice(_ p: IcePiece) {
        let b = mb(.PAINT)
        b.identity()
        b.color(0.78, 0.92, 1.05)
        let hw = p.width * 0.46
        let n = Swift.max(2, Kt.toInt((p.sheetS1 - p.sheetS0) / 0.5))
        var prevL = -1, prevR = -1
        for i in 0...n {
            let ss = p.sheetS0 + (p.sheetS1 - p.sheetS0) * Float(i) / Float(n)
            let l = worldAt(ss, -hw, 0.012)
            let li = b.vert(l.x, l.y, l.z, 0, 1, 0, 0, Float(i) * 0.3)
            let r = worldAt(ss, hw, 0.012)
            let ri = b.vert(r.x, r.y, r.z, 0, 1, 0, 1, Float(i) * 0.3)
            if prevL >= 0 { b.quad(prevL, prevR, ri, li) }
            prevL = li; prevR = ri
        }
        // snow drifts along both edges
        let snow = mb(.PAINT)
        var ss = p.s0 + 0.4
        while ss < p.s1 - 0.3 {
            for side: Float in [-1, 1] where rng.next() < 0.8 {
                let sz = 0.14 + rng.next() * 0.16
                snow.color(1.08, 1.1, 1.14)
                atFrame(snow, ss + rng.next() * 0.4, side * (p.width * 0.5 - 0.05), -0.02).scale(1.6, 0.6, 1.2)
                snow.sphere(sz, 8, 5)
            }
            ss += 0.9
        }
    }

    private func dunes(_ p: DunePiece) {
        let sand = mb(.PAINT)
        var ss = p.s0 + 0.5
        while ss < p.s1 - 0.4 {
            for side: Float in [-1, 1] where rng.next() < 0.85 {
                let sz = 0.18 + rng.next() * 0.2
                sand.color(0.98, 0.8, 0.52)
                atFrame(sand, ss, side * (p.width * 0.5 - 0.02), p.height(ss) - 0.03).scale(1.5, 0.55, 1.3)
                sand.sphere(sz, 8, 5)
            }
            ss += 0.8
        }
        // a dusting of sand on the deck crests
        let dust = mb(.PAINT); dust.color(1.0, 0.84, 0.58)
        for k in 0..<p.waves {
            let crest = p.d0 + p.lambda * (Float(k) + 0.5)
            atFrame(dust, crest, 0, p.height(crest) - 0.02).scale(p.width * 0.42, 0.06, p.lambda * 0.22)
            dust.sphere(1, 12, 6)
        }
    }

    private func lanternBridge(_ p: LanternPiece) {
        // planks fall away once their light has gone out
        let pd = MeshBuilder(64)
        pd.color(0.82, 0.74, 0.66)
        pd.identity().translate(0, -0.035, 0)
        pd.box(p.width * 0.5, 0.035, 0.135, 0.1, 0.02, 0.1 + p.width * 0.5, 0.48)
        let data = pd.build()
        for i in 0..<p.count {
            let s = p.plankS(i)
            let base = frame(s)
            let spin = (Noise.hash(i, level.number, 5) - 0.5) * 120
            dyn.append(DynObj(data, .PLANK, s, nil) { _, m in
                let d = p.drop(i)
                if d > 3 { return false }
                let shake: Float = (p.dropStart[i] >= 0 && d == 0) ? Kt.sin(p.time * 60) * 0.015 : 0
                Matrix.translateM(&m, base, shake, -0.5 * 9 * d * d, 0)
                if d > 0 { Matrix.rotateM(&m, spin * d, 1, 0, 0.3) }
                return true
            })
        }
        // lantern posts, alternating sides; each bulb goes dark when the darkness passes it
        let wood = mb(.WOOD); wood.color(0.9, 0.82, 0.74)
        let metal = mb(.METAL); metal.color(0.3, 0.27, 0.24)
        let bulb = MeshBuilder(256)
        bulb.color(1, 0.78, 0.35)
        bulb.identity().cylinder(0.1, 0.1, -0.06, 0.26, 8)
        let bulbData = bulb.build()
        var ss = p.s0 + 1
        var side: Float = 1
        while ss < p.s1 - 0.5 {
            let u = side * (p.width * 0.5 + 0.12)
            atFrame(wood, ss, u, 0.55); wood.box(0.05, 0.6, 0.05)
            atFrame(metal, ss, u, 1.42); metal.cylinder(0.15, 0.04, 0, 0.13, 8)
            atFrame(metal, ss, u, 1.08); metal.cylinder(0.13, 0.13, 0, 0.04, 8)
            let base = frame(ss)
            let at = ss
            dyn.append(DynObj(bulbData, .GLOW, ss, nil) { _, m in
                if !p.lit(at) { return false }
                Matrix.translateM(&m, base, u, 1.14, 0)
                return true
            })
            side = -side
            ss += 2.2
        }
    }

    private func gumdrops(_ p: GumdropPiece) {
        let cols: [SIMD3<Float>] = [SIMD3(1.0, 0.42, 0.62), SIMD3(0.45, 0.9, 0.62), SIMD3(1.0, 0.86, 0.3),
                                    SIMD3(0.66, 0.5, 1.0), SIMD3(1.0, 0.6, 0.3)]
        for i in p.drops.indices {
            let d = p.drops[i]
            let c = cols[(i + level.number) % cols.count]
            let gb = MeshBuilder(1024)
            gb.color(c.x, c.y, c.z)
            gb.identity().scale(1, 1.25, 1)
            gb.sphere(d[2], 16, 10)
            // sugar crystals
            gb.color(min(c.x * 1.25, 1.3), min(c.y * 1.25, 1.3), min(c.z * 1.25, 1.3))
            for k in 0..<10 {
                let a = Float(k) * 2.39996
                let h = 0.15 + Float(k % 5) * 0.17
                let rr = d[2] * Kt.sqrt(Kt.max(0, 1 - h * h))
                gb.identity().translate(Kt.cos(a) * rr, d[2] * 1.25 * h, Kt.sin(a) * rr)
                gb.box(0.03, 0.03, 0.03)
            }
            let base = frame(d[0])
            let u = d[1]
            dyn.append(DynObj(gb.build(), .PAINT, d[0], nil) { _, m in
                let w = p.wobble(i)
                Matrix.translateM(&m, base, u, 0, 0)
                Matrix.scaleM(&m, 1 + 0.18 * w, 1 - 0.22 * w, 1 + 0.18 * w)
                return true
            })
        }
    }

    // ---- scenery ----------------------------------------------------------------------------------

    private func clearOfTrack(_ x: Float, _ z: Float, _ sNear: Float, _ minDist: Float) -> Bool {
        var s = Kt.max(0, sNear - 70)
        let e = Kt.min(tr.length, sNear + 70)
        while s <= e {
            let dx = tr.x(s) - x, dz = tr.z(s) - z
            if dx * dx + dz * dz < minDist * minDist { return false }
            s += 2
        }
        return true
    }

    private func scenery(_ s0: Float, _ s1: Float) {
        var s = s0 + rng.range(2, 8)
        var side: Float = rng.next() < 0.5 ? -1 : 1
        while s < s1 {
            let off = rng.range(7, 20)
            let c = worldAt(s, side * off)
            if clearOfTrack(c.x, c.z, s, 5.5) { island(c.x, c.z, rng.range(1.7, 3.3), true) }
            if rng.next() < 0.45 {
                let f = worldAt(s + 4, -side * rng.range(26, 55))
                if clearOfTrack(f.x, f.z, s, 9) { island(f.x, f.z, rng.range(2.5, 5), false) }
            }
            if rng.next() < 0.6 {
                let sg: Float = rng.next() < 0.5 ? -1 : 1
                let r = worldAt(s + 2, sg * rng.range(4, 14))
                if clearOfTrack(r.x, r.z, s, 3.4) { let sz = rng.range(0.6, 1.8); rock(r.x, r.z, sz, 0.35); foamRing(r.x, r.z, sz * 1.6) }
            }
            if rng.next() < 0.5 {
                let sg: Float = rng.next() < 0.5 ? -1 : 1
                let pd = worldAt(s + 5, sg * rng.range(4, 9))
                if clearOfTrack(pd.x, pd.z, s, 3) { lilyCluster(pd.x, pd.z) }
            }
            side = -side
            s += rng.range(8, 15)
        }
        // tall mossy rock pillars on the horizon
        if rng.next() < 0.75 {
            let ks = (s0 + s1) * 0.5
            let sg: Float = rng.next() < 0.5 ? -1 : 1
            let k = worldAt(ks, sg * rng.range(55, 95))
            if clearOfTrack(k.x, k.z, ks, 20) {
                let rad = rng.range(5, 9)
                let hgt = rng.range(12, 26)
                karst(k.x, k.z, rad, hgt)
            }
        }
    }

    private func island(_ x: Float, _ z: Float, _ radius: Float, _ near: Bool) {
        let sand = mb(.SAND)
        sand.color(1, 1, 1)
        sand.identity().translate(x, -0.35, z).scale(radius, 0.7, radius * rng.range(0.8, 1.2))
        sand.sphere(1, 12, 5)
        foamRing(x, z, radius * 1.45)
        let palms = near ? 1 + rng.int(3) : 1 + rng.int(2)
        for i in 0..<palms {
            let a = rng.next() * 6.28
            let d = i == 0 ? rng.next() * radius * 0.25 : rng.range(0.4, 0.7) * radius
            palm(x + cos(a) * d, z + sin(a) * d, rng.range(5.5, 10.5))
        }
        if near {
            let bushes = 2 + rng.int(3)
            for _ in 0..<bushes {
                let a = rng.next() * 6.28
                let d = rng.range(0.3, 0.75) * radius
                bush(x + cos(a) * d, 0.25, z + sin(a) * d, rng.range(0.8, 1.4))
            }
            if rng.next() < 0.7 { let a = rng.next() * 6.28; lilyCluster(x + radius * 1.6 * cos(a), z + radius * 1.6 * sin(a)) }
        }
        let rocks = rng.int(3)
        for _ in 0..<rocks {
            let a = rng.next() * 6.28
            rock(x + cos(a) * radius * 0.9, z + sin(a) * radius * 0.9, rng.range(0.4, 1.0), 0.2)
        }
    }

    /// A fan of short fronds growing out of the sand.
    private func bush(_ x: Float, _ y: Float, _ z: Float, _ size: Float) {
        let leaves = mb(.FROND)
        leaves.identity()
        let n = 6 + rng.int(3)
        for f in 0..<n {
            let az = Float(f) / Float(n) * 6.2832 + rng.range(-0.3, 0.3)
            let len = size * rng.range(0.8, 1.2)
            let pitch = rng.range(0.6, 1.2)
            let dx = cos(az), dz = sin(az)
            let sx = -dz, sz = dx
            let segs = 4
            let b0 = leaves.vertexCount
            for k in 0...segs {
                let t = Float(k) / Float(segs)
                let d = len * t
                let px = x + dx * d * cos(pitch), pz = z + dz * d * cos(pitch)
                let py = y + sin(pitch) * d - 0.35 * d * d
                let w = 0.32 * size * sin(t * LevelMesh.PIf).coerceAtLeast(0.1)
                leaves.color(0.95, 1.05, 0.9, 1 - t * 0.3)
                leaves.vert(px - sx * w, py - w * 0.3, pz - sz * w, 0, 1, 0, 0.1 + t * 0.85, 0)
                leaves.vert(px, py, pz, 0, 1, 0, 0.1 + t * 0.85, 0.5)
                leaves.vert(px + sx * w, py - w * 0.3, pz + sz * w, 0, 1, 0, 0.1 + t * 0.85, 1)
            }
            for k in 0..<segs {
                let a0 = b0 + k * 3, a1 = a0 + 3
                leaves.quad(a0, a1, a1 + 1, a0 + 1)
                leaves.quad(a0 + 1, a1 + 1, a1 + 2, a0 + 2)
            }
        }
    }

    private func lilyCluster(_ x: Float, _ z: Float) {
        let w = mb(.WHITE)
        let n = 3 + rng.int(4)
        for _ in 0..<n {
            let px = x + rng.range(-1.6, 1.6)
            let pz = z + rng.range(-1.6, 1.6)
            let r = rng.range(0.28, 0.55)
            let rot = rng.next() * 6.28
            let g = rng.range(0.85, 1.1)
            w.color(0.30 * g, 0.58 * g, 0.22 * g)
            w.identity()
            let c0 = w.vert(px, 0.02, pz, 0, 1, 0, 0.5, 0.5)
            let seg = 12
            let start = w.vertexCount
            for k in 0...seg {
                // leave a notch cut into the pad
                let a = rot + 0.35 + Float(k) / Float(seg) * (6.2832 - 0.7)
                w.vert(px + cos(a) * r, 0.02, pz + sin(a) * r, 0, 1, 0, 0.5, 0.5)
            }
            for k in 0..<seg { w.tri(c0, start + k + 1, start + k) }
            if rng.next() < 0.25 {
                w.color(1, 0.6, 0.78)
                w.identity().translate(px, 0.08, pz); w.sphere(0.09, 6, 4)
                w.color(1, 0.92, 0.4)
                w.identity().translate(px, 0.15, pz); w.sphere(0.035, 4, 3)
            }
        }
    }

    /// Tall limestone pillar with moss and a palm or two on top.
    private func karst(_ x: Float, _ z: Float, _ radius: Float, _ height: Float) {
        let b = mb(.ROCK)
        let seed = rng.int(100000)
        let slices = 14, stacks = 10
        let base = b.vertexCount
        b.identity()
        for j in 0...stacks {
            let t = Float(j) / Float(stacks)
            let y = t * height - 1
            let prof = (1 - 0.35 * t) * (0.85 + 0.25 * sin(t * 3.1 + Float(seed))) * (t > 0.92 ? (1 - (t - 0.92) / 0.08 * 0.5) : 1)
            for i in 0...slices {
                let ii = i == slices ? 0 : i
                let a = Float(i) / Float(slices) * 6.2832
                let disp = 0.8 + 0.4 * Noise.hash(ii * 7 + j * 131, seed, 9)
                let rr = radius * prof * disp
                let moss = smoothstep(0.55, 0.95, t) * 0.6
                let g = 0.85 + 0.2 * Noise.hash(ii, j, seed)
                b.color(mix(g, 0.6, moss), mix(g * 0.98, 0.85, moss), mix(g * 0.9, 0.5, moss))
                b.vert(x + cos(a) * rr, y, z + sin(a) * rr, cos(a), 0.15, sin(a), Float(i) / Float(slices) * 3, t * height * 0.15)
            }
        }
        let row = slices + 1
        for j in 0..<stacks { for i in 0..<slices {
            let a0 = base + j * row + i, a1 = a0 + row
            b.tri(a0, a1, a0 + 1); b.tri(a0 + 1, a1, a1 + 1)
        } }
        let sand = mb(.SAND); sand.color(0.75, 1, 0.7)
        sand.identity().translate(x, height - 1.1, z).scale(radius * 0.62, 0.6, radius * 0.62)
        sand.sphere(1, 12, 6)
        palm(x + radius * 0.15, z, rng.range(4, 6.5), height - 0.9)
        if rng.next() < 0.6 { palm(x - radius * 0.25, z + radius * 0.2, rng.range(3.5, 5), height - 0.9) }
        foamRing(x, z, radius * 1.5)
    }

    private func rock(_ x: Float, _ z: Float, _ size: Float, _ sink: Float) {
        let b = mb(.ROCK)
        let seed = rng.int(100000)
        let slices = 9, stacks = 6
        let sy = rng.range(0.55, 0.9)
        let base = b.vertexCount
        b.identity()
        for j in 0...stacks {
            let lat = (0.5 - Float(j) / Float(stacks)) * LevelMesh.PIf
            for i in 0...slices {
                let lon = Float(i) / Float(slices) * 6.2831855
                let nx = cos(lat) * cos(lon), ny = sin(lat), nz = cos(lat) * sin(lon)
                let ii = i == slices ? 0 : i
                let disp = 0.75 + 0.5 * Noise.hash(ii * 7 + j * 131, seed, 5)
                let px = nx * size * disp, py = ny * size * disp * sy, pz = nz * size * disp
                let moss = smoothstep(0.35, 0.8, ny) * 0.7
                let g = 0.82 + 0.25 * Noise.hash(ii, j, seed)
                b.color(mix(g, 0.55, moss), mix(g, 0.8, moss), mix(g * 0.95, 0.45, moss))
                b.vert(x + px, py - size * sy * sink, z + pz, nx, ny, nz, Float(i) / Float(slices) * 2, Float(j) / Float(stacks))
            }
        }
        let row = slices + 1
        for j in 0..<stacks { for i in 0..<slices {
            let a0 = base + j * row + i, a1 = a0 + row
            b.tri(a0, a0 + 1, a1); b.tri(a0 + 1, a1 + 1, a1)
        } }
    }

    private func palm(_ x: Float, _ z: Float, _ height: Float, _ baseY: Float = 0) {
        let trunk = mb(.TRUNK)
        let leaves = mb(.FROND)
        let leanA = rng.next() * 6.28
        let lean = rng.range(0.8, 2.4) * (height / 8)
        let segs = 8, sides = 6
        let base = trunk.vertexCount
        trunk.identity()
        var topX = x, topY = baseY, topZ = z
        for j in 0...segs {
            let t = Float(j) / Float(segs)
            let bend = t * t
            let cx = x + cos(leanA) * lean * bend
            let cz = z + sin(leanA) * lean * bend
            let cy = baseY + t * height
            // flared base, gentle taper, slight ring swelling
            let r = (mix(0.30, 0.15, t) + 0.12 * (1 - smoothstep(0, 0.12, t))) * (1 + 0.04 * sin(t * 40))
            let sway = t * t * 0.14
            for i in 0...sides {
                let a = Float(i) / Float(sides) * 6.2831855
                trunk.color(1, 1, 1, 1 - sway)
                trunk.vert(cx + cos(a) * r, cy, cz + sin(a) * r, cos(a), 0, sin(a), Float(i) / Float(sides), t * height * 0.6)
            }
            if j == segs { topX = cx; topY = cy; topZ = cz }
        }
        let row = sides + 1
        for j in 0..<segs { for i in 0..<sides {
            let a0 = base + j * row + i, a1 = a0 + row
            trunk.tri(a0, a1, a0 + 1); trunk.tri(a0 + 1, a1, a1 + 1)
        } }
        let nuts = mb(.WHITE)
        for k in 0..<3 {
            let a = Float(k) * 2.1 + rng.next() * 0.4
            nuts.color(0.36 + 0.1 * Float(k % 2), 0.25 + 0.08 * Float(k % 2), 0.11, 0.86)
            nuts.identity().translate(topX + cos(a) * 0.22, topY - 0.22 - Float(k % 2) * 0.1, topZ + sin(a) * 0.22)
            nuts.sphere(0.13, 5, 3)
        }
        leaves.identity()
        let scale = (height / 8).coerceIn(0.7, 1.25)
        // lower drooping crown + upper, shorter, more upright crown
        for tier in 0...1 {
            let fronds = tier == 0 ? 8 + rng.int(2) : 4 + rng.int(2)
            for f in 0..<fronds {
                let az = (Float(f) + Float(tier) * 0.5) / Float(fronds) * 6.2831855 + rng.range(-0.2, 0.2)
                let len = (tier == 0 ? rng.range(2.8, 3.9) : rng.range(1.8, 2.5)) * scale
                let pitch = tier == 0 ? rng.range(0.1, 0.5) : rng.range(0.7, 1.05)
                let droop = tier == 0 ? rng.range(0.24, 0.36) : rng.range(0.2, 0.3)
                let tint = rng.range(0.85, 1.1)
                frond(leaves, topX, topY + Float(tier) * 0.12, topZ, az, len, pitch, droop, tint)
            }
        }
    }

    private func frond(_ leaves: MeshBuilder, _ x: Float, _ y: Float, _ z: Float, _ az: Float, _ len: Float, _ pitch: Float, _ droop: Float, _ tint: Float) {
        let dx = cos(az), dz = sin(az)
        let sx = -dz, sz = dx
        let n = 6
        let b0 = leaves.vertexCount
        for k in 0...n {
            let t = Float(k) / Float(n)
            let d = len * t
            let px = x + dx * d
            let pz = z + dz * d
            let py = y + sin(pitch) * d - droop * d * d
            let w = 0.66 * sin(t * LevelMesh.PIf).coerceAtLeast(0.08) * (1 - 0.25 * t) * (len / 3.2).coerceIn(0.7, 1.2)
            let fold = w * 0.38
            let sway = 0.05 + t * 0.42
            leaves.color(tint, tint, tint, 1 - sway)
            leaves.vert(px - sx * w, py - fold, pz - sz * w, 0, 1, 0, t, 0)
            leaves.vert(px, py, pz, 0, 1, 0, t, 0.5)
            leaves.vert(px + sx * w, py - fold, pz + sz * w, 0, 1, 0, t, 1)
        }
        for k in 0..<n {
            let a0 = b0 + k * 3, a1 = a0 + 3
            leaves.quad(a0, a1, a1 + 1, a0 + 1)
            leaves.quad(a0 + 1, a1 + 1, a1 + 2, a0 + 2)
        }
    }

    /// Mountain ring around the origin; the renderer re-centres it on the camera.
    static func mountains(_ seed: Int) -> MeshData {
        let b = MeshBuilder(1024)
        for layer in 0...1 {
            let radius: Float = layer == 0 ? 430 : 320
            let n = 140
            let base = b.vertexCount
            for i in 0...n {
                let a = Float(i) / Float(n) * 6.2831855
                let u = Float(i) / Float(n)
                let nz0 = Noise.fbm(u, 0.3 + Float(layer) * 0.37, 7, 4, seed + layer * 11)
                let h: Float = (layer == 0 ? 22 : 10) + (layer == 0 ? 46 : 22) * (nz0 * nz0 * 1.6)
                let cx = Kt.cos(a) * radius, cz = Kt.sin(a) * radius
                let nx = -Kt.cos(a), nz = -Kt.sin(a)
                if layer == 0 { b.color(0.62, 0.72, 0.70) } else { b.color(0.42, 0.58, 0.40) }
                b.vert(cx, -2, cz, nx, 0.3, nz, u * 20, 1)
                if layer == 0 { b.color(0.78, 0.84, 0.80) } else { b.color(0.55, 0.70, 0.45) }
                b.vert(cx * 1.0, h, cz * 1.0, nx * 0.6, 0.8, nz * 0.6, u * 20, 0)
            }
            for i in 0..<n {
                let a0 = base + i * 2
                b.quad(a0, a0 + 1, a0 + 3, a0 + 2)
            }
        }
        return b.build()
    }
}
