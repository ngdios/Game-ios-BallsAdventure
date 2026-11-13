import Foundation
import Metal
import simd
import GameKit

// Port of Kotlin `engine/Mesh.kt`.

/// Interleaved vertex layout: position(3) normal(3) uv(2) color(4).
let STRIDE = 12

/// CPU mesh data (bounds are used for culling).
final class MeshData {
    let vertices: [Float]
    let indices: [UInt32]
    let cx: Float, cy: Float, cz: Float, radius: Float

    init(_ vertices: [Float], _ indices: [UInt32]) {
        self.vertices = vertices
        self.indices = indices
        var minX = Float.greatestFiniteMagnitude, minY = Float.greatestFiniteMagnitude, minZ = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude, maxZ = -Float.greatestFiniteMagnitude
        var i = 0
        while i < vertices.count {
            let x = vertices[i], y = vertices[i + 1], z = vertices[i + 2]
            if x < minX { minX = x }; if y < minY { minY = y }; if z < minZ { minZ = z }
            if x > maxX { maxX = x }; if y > maxY { maxY = y }; if z > maxZ { maxZ = z }
            i += STRIDE
        }
        if vertices.isEmpty { minX = 0; minY = 0; minZ = 0; maxX = 0; maxY = 0; maxZ = 0 }
        cx = (minX + maxX) / 2; cy = (minY + maxY) / 2; cz = (minZ + maxZ) / 2
        let dx = maxX - cx, dy = maxY - cy, dz = maxZ - cz
        radius = (dx * dx + dy * dy + dz * dz).squareRoot()
    }

    var isEmpty: Bool { indices.isEmpty }
}

/// GPU mesh (vertex + index MTLBuffers). Buffers are created once (on any thread) and never touched per frame.
final class Mesh {
    let data: MeshData
    let count: Int
    private let vbuf: MTLBuffer?
    private let ibuf: MTLBuffer?

    init(_ data: MeshData) {
        self.data = data
        count = data.indices.count
        if count > 0 {
            vbuf = data.vertices.withUnsafeBytes { Gl.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
            ibuf = data.indices.withUnsafeBytes { Gl.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        } else {
            vbuf = nil; ibuf = nil
        }
    }

    @inline(__always)
    func draw(_ enc: MTLRenderCommandEncoder) {
        guard count > 0, let vb = vbuf, let ib = ibuf else { return }
        enc.setVertexBuffer(vb, offset: 0, index: 0)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
    }
}

/// Growable mesh builder with a current transform. All primitive helpers emit in local space and
/// get transformed by [m].
final class MeshBuilder {
    private var v: [Float]
    private var idx: [UInt32]
    var m = matrix_identity_float4x4
    var r: Float = 1, g: Float = 1, b: Float = 1, a: Float = 1

    init(_ initial: Int = 4096) {
        v = []; v.reserveCapacity(initial * STRIDE)
        idx = []; idx.reserveCapacity(initial * 2)
    }

    var vertexCount: Int { v.count / STRIDE }
    var isEmpty: Bool { idx.isEmpty }

    @discardableResult
    func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> MeshBuilder { self.r = r; self.g = g; self.b = b; self.a = a; return self }
    @discardableResult
    func identity() -> MeshBuilder { m = matrix_identity_float4x4; return self }

    /// Sets the transform from an origin and three basis axes (columns).
    @discardableResult
    func basis(_ ox: Float, _ oy: Float, _ oz: Float, _ xx: Float, _ xy: Float, _ xz: Float,
               _ yx: Float, _ yy: Float, _ yz: Float, _ zx: Float, _ zy: Float, _ zz: Float) -> MeshBuilder {
        m = simd_float4x4(columns: (SIMD4(xx, xy, xz, 0), SIMD4(yx, yy, yz, 0), SIMD4(zx, zy, zz, 0), SIMD4(ox, oy, oz, 1)))
        return self
    }

    @discardableResult
    func translate(_ x: Float, _ y: Float, _ z: Float) -> MeshBuilder { Matrix.translateM(&m, x, y, z); return self }
    @discardableResult
    func rotate(_ deg: Float, _ x: Float, _ y: Float, _ z: Float) -> MeshBuilder { Matrix.rotateM(&m, deg, x, y, z); return self }
    @discardableResult
    func scale(_ x: Float, _ y: Float, _ z: Float) -> MeshBuilder { Matrix.scaleM(&m, x, y, z); return self }

    /// Adds a vertex (local coords) and returns its index.
    @discardableResult
    func vert(_ px: Float, _ py: Float, _ pz: Float, _ nx: Float, _ ny: Float, _ nz: Float, _ u: Float, _ vv: Float) -> Int {
        let c0 = m.columns.0, c1 = m.columns.1, c2 = m.columns.2, c3 = m.columns.3
        let x = c0.x * px + c1.x * py + c2.x * pz + c3.x
        let y = c0.y * px + c1.y * py + c2.y * pz + c3.y
        let z = c0.z * px + c1.z * py + c2.z * pz + c3.z
        var tx = c0.x * nx + c1.x * ny + c2.x * nz
        var ty = c0.y * nx + c1.y * ny + c2.y * nz
        var tz = c0.z * nx + c1.z * ny + c2.z * nz
        let l = (tx * tx + ty * ty + tz * tz).squareRoot()
        if l > 1e-6 { tx /= l; ty /= l; tz /= l }
        let o = v.count
        v.append(x); v.append(y); v.append(z)
        v.append(tx); v.append(ty); v.append(tz)
        v.append(u); v.append(vv)
        v.append(r); v.append(g); v.append(b); v.append(a)
        return o / STRIDE
    }

    @inline(__always)
    func tri(_ i0: Int, _ i1: Int, _ i2: Int) { idx.append(UInt32(i0)); idx.append(UInt32(i1)); idx.append(UInt32(i2)) }
    @inline(__always)
    func quad(_ i0: Int, _ i1: Int, _ i2: Int, _ i3: Int) { tri(i0, i1, i2); tri(i0, i2, i3) }

    /// Axis-aligned box in local space centered at origin with half extents. uvScale maps faces.
    func box(_ hx: Float, _ hy: Float, _ hz: Float, _ u0: Float = 0, _ v0: Float = 0, _ u1: Float = 1, _ v1: Float = 1) {
        // +Y top
        face(-hx, hy, hz, hx, hy, hz, hx, hy, -hz, -hx, hy, -hz, 0, 1, 0, u0, v0, u1, v1)
        // -Y bottom
        face(-hx, -hy, -hz, hx, -hy, -hz, hx, -hy, hz, -hx, -hy, hz, 0, -1, 0, u0, v0, u1, v1)
        let sv = (v1 - v0) * 0.25
        // +Z
        face(-hx, -hy, hz, hx, -hy, hz, hx, hy, hz, -hx, hy, hz, 0, 0, 1, u0, v0, u1, v0 + sv)
        // -Z
        face(hx, -hy, -hz, -hx, -hy, -hz, -hx, hy, -hz, hx, hy, -hz, 0, 0, -1, u0, v0, u1, v0 + sv)
        // +X
        face(hx, -hy, hz, hx, -hy, -hz, hx, hy, -hz, hx, hy, hz, 1, 0, 0, u0, v0, u0 + sv, v1)
        // -X
        face(-hx, -hy, -hz, -hx, -hy, hz, -hx, hy, hz, -hx, hy, -hz, -1, 0, 0, u0, v0, u0 + sv, v1)
    }

    private func face(_ x0: Float, _ y0: Float, _ z0: Float, _ x1: Float, _ y1: Float, _ z1: Float,
                      _ x2: Float, _ y2: Float, _ z2: Float, _ x3: Float, _ y3: Float, _ z3: Float,
                      _ nx: Float, _ ny: Float, _ nz: Float, _ u0: Float, _ v0: Float, _ u1: Float, _ v1: Float) {
        let a0 = vert(x0, y0, z0, nx, ny, nz, u0, v1)
        let a1 = vert(x1, y1, z1, nx, ny, nz, u1, v1)
        let a2 = vert(x2, y2, z2, nx, ny, nz, u1, v0)
        let a3 = vert(x3, y3, z3, nx, ny, nz, u0, v0)
        quad(a0, a1, a2, a3)
    }

    /// Cylinder along local Y from y0 to y1.
    func cylinder(_ r0: Float, _ r1: Float, _ y0: Float, _ y1: Float, _ sides: Int, caps: Bool = true, vRepeat: Float = 1, uRepeat: Float = 1) {
        let base = vertexCount
        for i in 0...sides {
            let t = Float(i) / Float(sides)
            let ang = t * 6.2831855
            let c = Kt.cos(ang), s = Kt.sin(ang)
            vert(c * r0, y0, s * r0, c, 0, s, t * uRepeat, vRepeat)
            vert(c * r1, y1, s * r1, c, 0, s, t * uRepeat, 0)
        }
        for i in 0..<sides {
            let a0 = base + i * 2
            quad(a0, a0 + 1, a0 + 3, a0 + 2)
        }
        if caps {
            disc(r1, y1, sides, true)
            disc(r0, y0, sides, false)
        }
    }

    func disc(_ radius: Float, _ y: Float, _ sides: Int, _ up: Bool) {
        let ny: Float = up ? 1 : -1
        let c0 = vert(0, y, 0, 0, ny, 0, 0.5, 0.5)
        let start = vertexCount
        for i in 0...sides {
            let ang = Float(i) / Float(sides) * 6.2831855
            vert(Kt.cos(ang) * radius, y, Kt.sin(ang) * radius, 0, ny, 0, 0.5 + Kt.cos(ang) * 0.5, 0.5 + Kt.sin(ang) * 0.5)
        }
        for i in 0..<sides {
            if up { tri(c0, start + i + 1, start + i) } else { tri(c0, start + i, start + i + 1) }
        }
    }

    /// UV sphere; uv matches the equirect ball skin layout.
    func sphere(_ radius: Float, _ slices: Int, _ stacks: Int) {
        let base = vertexCount
        for j in 0...stacks {
            let vv = Float(j) / Float(stacks)
            let lat = (0.5 - vv) * 3.1415927
            let cl = Kt.cos(lat), sl = Kt.sin(lat)
            for i in 0...slices {
                let uu = Float(i) / Float(slices)
                let lon = uu * 6.2831855 - 3.1415927
                let x = cl * Kt.sin(lon), z = cl * Kt.cos(lon)
                vert(x * radius, sl * radius, z * radius, x, sl, z, uu, vv)
            }
        }
        let row = slices + 1
        for j in 0..<stacks { for i in 0..<slices {
            let a0 = base + j * row + i
            let a1 = a0 + row
            tri(a0, a1, a0 + 1)
            tri(a0 + 1, a1, a1 + 1)
        } }
    }

    /// Box with chamfered top edges so planks and beams catch the light along their edges.
    /// Top face spans [u0,u1]x[v0,v1].
    func bevelBox(_ hx: Float, _ hy: Float, _ hz: Float, _ bev: Float, _ u0: Float = 0, _ v0: Float = 0, _ u1: Float = 1, _ v1: Float = 1, bottom: Bool = true) {
        let b = bev.coerceAtMost(hz * 0.45).coerceAtMost(hy * 0.9)
        let iz = hz - b, ty = hy, my = hy - b
        let dv = (v1 - v0) * b / (2 * hz)
        let k: Float = 0.7071
        // top, then chamfers along the two long edges (these catch the light)
        face(-hx, ty, iz, hx, ty, iz, hx, ty, -iz, -hx, ty, -iz, 0, 1, 0, u0, v0 + dv, u1, v1 - dv)
        quadFix(-hx, my, hz, hx, my, hz, hx, ty, iz, -hx, ty, iz, 0, k, k, u0, v1 - dv, u1, v1)
        quadFix(hx, my, -hz, -hx, my, -hz, -hx, ty, -iz, hx, ty, -iz, 0, k, -k, u0, v0, u1, v0 + dv)
        let sv = (v1 - v0) * 0.25
        face(-hx, -hy, hz, hx, -hy, hz, hx, my, hz, -hx, my, hz, 0, 0, 1, u0, v0, u1, v0 + sv)
        face(hx, -hy, -hz, -hx, -hy, -hz, -hx, my, -hz, hx, my, -hz, 0, 0, -1, u0, v0, u1, v0 + sv)
        // end caps include the chamfer profile
        let e0 = vert(hx, -hy, hz, 1, 0, 0, u0, v1), e1 = vert(hx, -hy, -hz, 1, 0, 0, u0, v0)
        let e2 = vert(hx, my, -hz, 1, 0, 0, u0 + sv, v0), e3 = vert(hx, ty, -iz, 1, 0, 0, u0 + sv, v0 + dv)
        let e4 = vert(hx, ty, iz, 1, 0, 0, u0 + sv, v1 - dv), e5 = vert(hx, my, hz, 1, 0, 0, u0 + sv, v1)
        tri(e0, e1, e2); tri(e0, e2, e3); tri(e0, e3, e4); tri(e0, e4, e5)
        let w0 = vert(-hx, -hy, -hz, -1, 0, 0, u0, v0), w1 = vert(-hx, -hy, hz, -1, 0, 0, u0, v1)
        let w2 = vert(-hx, my, hz, -1, 0, 0, u0 + sv, v1), w3 = vert(-hx, ty, iz, -1, 0, 0, u0 + sv, v1 - dv)
        let w4 = vert(-hx, ty, -iz, -1, 0, 0, u0 + sv, v0 + dv), w5 = vert(-hx, my, -hz, -1, 0, 0, u0 + sv, v0)
        tri(w0, w1, w2); tri(w0, w2, w3); tri(w0, w3, w4); tri(w0, w4, w5)
        if bottom { face(-hx, -hy, -hz, hx, -hy, -hz, hx, -hy, hz, -hx, -hy, hz, 0, -1, 0, u0, v0, u1, v1) }
    }

    /// Quad given counter-clockwise from the outside, with explicit normal and UV rect.
    private func quadFix(_ x0: Float, _ y0: Float, _ z0: Float, _ x1: Float, _ y1: Float, _ z1: Float,
                         _ x2: Float, _ y2: Float, _ z2: Float, _ x3: Float, _ y3: Float, _ z3: Float,
                         _ nx: Float, _ ny: Float, _ nz: Float, _ u0: Float, _ v0: Float, _ u1: Float, _ v1: Float) {
        let a0 = vert(x0, y0, z0, nx, ny, nz, u0, v1)
        let a1 = vert(x1, y1, z1, nx, ny, nz, u1, v1)
        let a2 = vert(x2, y2, z2, nx, ny, nz, u1, v0)
        let a3 = vert(x3, y3, z3, nx, ny, nz, u0, v0)
        quad(a0, a1, a2, a3)
    }

    /// Surface of revolution around local X. [radius] gives the radius at t in [0,1] along [x0,x1].
    /// Each of the [sides] segments gets its own vertices so it shades as a flat stave.
    func lathe(_ x0: Float, _ x1: Float, _ rings: Int, _ sides: Int, _ staves: Bool, _ radius: (Float) -> Float, _ shade: ((Int) -> Float)? = nil) {
        let baseR = r, baseG = g, baseB = b
        for sIdx in 0..<sides {
            let a0 = Float(sIdx) / Float(sides) * 6.2831855
            let a1 = Float(sIdx + 1) / Float(sides) * 6.2831855
            let k = shade?(sIdx) ?? 1
            color(baseR * k, baseG * k, baseB * k, a)
            let am = (a0 + a1) * 0.5
            var prev0 = -1, prev1 = -1
            for j in 0...rings {
                let t = Float(j) / Float(rings)
                let x = x0 + (x1 - x0) * t
                let rr = radius(t)
                let n0y = staves ? Kt.cos(am) : Kt.cos(a0), n0z = staves ? Kt.sin(am) : Kt.sin(a0)
                let n1y = staves ? Kt.cos(am) : Kt.cos(a1), n1z = staves ? Kt.sin(am) : Kt.sin(a1)
                let i0 = vert(x, Kt.cos(a0) * rr, Kt.sin(a0) * rr, 0, n0y, n0z, Float(sIdx) / Float(sides), t)
                let i1 = vert(x, Kt.cos(a1) * rr, Kt.sin(a1) * rr, 0, n1y, n1z, Float(sIdx + 1) / Float(sides), t)
                if prev0 >= 0 { quad(prev0, prev1, i1, i0) }
                prev0 = i0; prev1 = i1
            }
        }
        color(baseR, baseG, baseB, a)
    }

    func build() -> MeshData { MeshData(v, idx) }

    func reset() { v.removeAll(keepingCapacity: true); idx.removeAll(keepingCapacity: true); identity(); color(1, 1, 1, 1) }
}
