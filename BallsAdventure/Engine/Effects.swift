import Foundation
import Metal
import simd
import GameKit

// Port of Kotlin `engine/Effects.kt`: CPU particles drawn as Metal points ([[point_size]]), water ripples,
// and the soft trail ribbon. GPU data goes through a ring of 3 preallocated buffers (frames in flight),
// so nothing is allocated per frame.

/// Frames the CPU may run ahead of the GPU; dynamic buffers are rotated over this many copies.
let FRAMES_IN_FLIGHT = 3

/// CPU particle system rendered as points, plus water ripples.
final class Effects: EffectSink {
    private let max = 700
    private var px: [Float], py: [Float], pz: [Float]
    private var vx: [Float], vy: [Float], vz: [Float]
    private var life: [Float], maxLife: [Float]
    private var size: [Float], grow: [Float]
    private var cr: [Float], cg: [Float], cb: [Float], ca: [Float]
    private var grav: [Float], drag: [Float]
    private var count = 0
    private let rng = Rng(Int64(99))

    /// ripples: x, z, age
    private(set) var ripples: [SIMD3<Float>] = []
    private var pendingRipples: [SIMD3<Float>] = []
    private let rippleLock = NSLock()

    private var buffers: [MTLBuffer] = []

    init() {
        let z = [Float](repeating: 0, count: max)
        px = z; py = z; pz = z; vx = z; vy = z; vz = z
        life = z; maxLife = z; size = z; grow = z
        cr = z; cg = z; cb = z; ca = z; grav = z; drag = z
        ripples.reserveCapacity(32); pendingRipples.reserveCapacity(32)
    }

    /// Kotlin `initGl()`: creates the per-frame vertex buffers (8 floats per particle).
    func initGl() {
        if !buffers.isEmpty { return }
        for _ in 0..<FRAMES_IN_FLIGHT {
            buffers.append(Gl.device.makeBuffer(length: max * 8 * 4, options: .storageModeShared)!)
        }
    }

    func clear() {
        count = 0
        ripples.removeAll(keepingCapacity: true)
        rippleLock.lock(); pendingRipples.removeAll(keepingCapacity: true); rippleLock.unlock()
    }

    private func spawn(_ x: Float, _ y: Float, _ z: Float, _ vxx: Float, _ vyy: Float, _ vzz: Float, _ l: Float, _ s: Float,
                       _ r: Float, _ g: Float, _ b: Float, _ a: Float, _ gr: Float, _ dr: Float, _ gw: Float = 0) {
        if count >= max { return }
        let i = count; count += 1
        px[i] = x; py[i] = y; pz[i] = z; vx[i] = vxx; vy[i] = vyy; vz[i] = vzz
        life[i] = l; maxLife[i] = l; size[i] = s; grow[i] = gw
        cr[i] = r; cg[i] = g; cb[i] = b; ca[i] = a; grav[i] = gr; drag[i] = dr
    }

    func splash(_ x: Float, _ y: Float, _ z: Float) {
        for _ in 0..<90 {
            let a = rng.next() * 6.283
            let sp = rng.range(0.6, 3.2)
            let up = rng.range(2.5, 7.5)
            let wcol = rng.range(0.85, 1)
            let l = rng.range(0.7, 1.3)
            let s = rng.range(0.10, 0.24)
            spawn(x + Kt.cos(a) * 0.2, y + 0.05, z + Kt.sin(a) * 0.2, Kt.cos(a) * sp, up, Kt.sin(a) * sp, l, s, wcol, wcol, 1, 0.9, 13, 0.4)
        }
        for _ in 0..<24 {
            let a = rng.next() * 6.283
            let vyy = rng.range(0.3, 1)
            let l = rng.range(0.8, 1.4)
            spawn(x + Kt.cos(a) * 0.5, y + 0.1, z + Kt.sin(a) * 0.5, Kt.cos(a) * 1.2, vyy, Kt.sin(a) * 1.2, l, 0.45, 1, 1, 1, 0.5, 0.5, 1.5, 0.6)
        }
        rippleLock.lock()
        pendingRipples.append(SIMD3(x, z, 0))
        pendingRipples.append(SIMD3(x, z, -0.25))
        pendingRipples.append(SIMD3(x, z, -0.55))
        rippleLock.unlock()
    }

    func sparkle(_ x: Float, _ y: Float, _ z: Float) {
        for _ in 0..<16 {
            let a = rng.next() * 6.283; let e = rng.range(-0.6, 1.2)
            let sp = rng.range(1.2, 2.6)
            let white = rng.next() < 0.35
            let l = rng.range(0.35, 0.6)
            let s = rng.range(0.08, 0.16)
            spawn(x, y, z, Kt.cos(a) * sp, e * sp, Kt.sin(a) * sp, l, s, 1, white ? 1 : 0.85, white ? 0.9 : 0.25, 1, 2, 3)
        }
    }

    func dust(_ x: Float, _ y: Float, _ z: Float, _ amount: Float) {
        let n = Kt.toInt(10 + 18 * amount)
        for _ in 0..<Swift.max(0, n) {
            let a = rng.next() * 6.283
            let sp = rng.range(0.8, 2.2) * amount
            let vyy = rng.range(0.2, 0.9)
            let l = rng.range(0.4, 0.75)
            let s = rng.range(0.15, 0.3)
            spawn(x + Kt.cos(a) * 0.3, y + 0.05, z + Kt.sin(a) * 0.3, Kt.cos(a) * sp, vyy, Kt.sin(a) * sp, l, s, 0.86, 0.80, 0.66, 0.55, 1.5, 3, 0.6)
        }
    }

    private static let confettiCols: [SIMD3<Float>] = [SIMD3(1, 0.3, 0.3), SIMD3(1, 0.85, 0.2), SIMD3(0.3, 0.7, 1), SIMD3(0.4, 0.9, 0.4), SIMD3(1, 0.5, 0.9), SIMD3(1, 1, 1)]

    func confetti(_ x: Float, _ y: Float, _ z: Float) {
        let cols = Effects.confettiCols
        for _ in 0..<160 {
            let a = rng.next() * 6.283
            let sp = rng.range(1.5, 4.5)
            let c = cols[rng.int(cols.count)]
            let vyy = rng.range(4, 9)
            let l = rng.range(1.8, 3)
            let s = rng.range(0.09, 0.15)
            spawn(x, y, z, Kt.cos(a) * sp, vyy, Kt.sin(a) * sp, l, s, c.x, c.y, c.z, 1, 5, 1.2)
        }
    }

    func boostBurst(_ x: Float, _ y: Float, _ z: Float) {
        for _ in 0..<26 {
            let a = rng.next() * 6.283
            let vyy = rng.range(0.5, 2)
            let l = rng.range(0.3, 0.55)
            let s = rng.range(0.1, 0.2)
            let g = rng.range(0.6, 0.9)
            spawn(x, y, z, Kt.cos(a) * 1.5, vyy, Kt.sin(a) * 1.5, l, s, 1, g, 0.2, 1, 0, 3)
        }
    }

    /// Continuous effects: a few sparkles off a boosted ball.
    func trailSpark(_ x: Float, _ y: Float, _ z: Float) {
        let ox = rng.range(-0.2, 0.2), oy = rng.range(-0.2, 0.2), oz = rng.range(-0.2, 0.2)
        spawn(x + ox, y + oy, z + oz, 0, 0.4, 0, 0.35, 0.12, 1, 0.8, 0.3, 0.9, 0, 1)
    }

    func update(_ dt: Float) {
        rippleLock.lock(); ripples.append(contentsOf: pendingRipples); pendingRipples.removeAll(keepingCapacity: true); rippleLock.unlock()
        var i = 0
        while i < count {
            life[i] -= dt
            if life[i] <= 0 || (py[i] < -0.05 && grav[i] > 1) {
                count -= 1
                let j = count
                px[i] = px[j]; py[i] = py[j]; pz[i] = pz[j]; vx[i] = vx[j]; vy[i] = vy[j]; vz[i] = vz[j]
                life[i] = life[j]; maxLife[i] = maxLife[j]; size[i] = size[j]; grow[i] = grow[j]
                cr[i] = cr[j]; cg[i] = cg[j]; cb[i] = cb[j]; ca[i] = ca[j]; grav[i] = grav[j]; drag[i] = drag[j]
                continue
            }
            let d = Kt.max(0, 1 - drag[i] * dt)
            vx[i] *= d; vy[i] = vy[i] * d - grav[i] * dt; vz[i] *= d
            px[i] += vx[i] * dt; py[i] += vy[i] * dt; pz[i] += vz[i] * dt
            size[i] += grow[i] * dt
            i += 1
        }
        var k = 0
        while k < ripples.count {
            ripples[k].z += dt
            if ripples[k].z > 1.8 { ripples.remove(at: k) } else { k += 1 }
        }
    }

    /// Kotlin `draw(shader)`: the points pipeline and its uniforms are bound by the renderer.
    func draw(_ enc: MTLRenderCommandEncoder, _ frame: Int) {
        if count == 0 || buffers.isEmpty { return }
        let buf = buffers[frame % buffers.count]
        let data = buf.contents().bindMemory(to: Float.self, capacity: max * 8)
        var o = 0
        for i in 0..<count {
            let t = life[i] / maxLife[i]
            data[o] = px[i]; data[o + 1] = py[i]; data[o + 2] = pz[i]
            data[o + 3] = cr[i]; data[o + 4] = cg[i]; data[o + 5] = cb[i]; data[o + 6] = ca[i] * Swift.min(1, t * 3)
            data[o + 7] = size[i]
            o += 8
        }
        enc.setVertexBuffer(buf, offset: 0, index: 0)
        enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
    }
}

/// Soft ribbon behind the ball.
final class Trail {
    private let n = 22
    private var xs: [Float], ys: [Float], zs: [Float]
    private var count = 0
    private var buffers: [MTLBuffer] = []
    private var ibo: MTLBuffer?

    init() {
        xs = [Float](repeating: 0, count: n); ys = xs; zs = xs
    }

    func initGl() {
        if !buffers.isEmpty { return }
        for _ in 0..<FRAMES_IN_FLIGHT {
            buffers.append(Gl.device.makeBuffer(length: n * 2 * STRIDE * 4, options: .storageModeShared)!)
        }
        var idx = [UInt32](repeating: 0, count: (n - 1) * 6)
        var k = 0
        for i in 0..<(n - 1) {
            let a = UInt32(i * 2)
            idx[k] = a; idx[k + 1] = a + 1; idx[k + 2] = a + 2; idx[k + 3] = a + 1; idx[k + 4] = a + 3; idx[k + 5] = a + 2
            k += 6
        }
        ibo = idx.withUnsafeBytes { Gl.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
    }

    func reset() { count = 0 }

    func push(_ x: Float, _ y: Float, _ z: Float) {
        if count > 0 {
            let dx = x - xs[0], dy = y - ys[0], dz = z - zs[0]
            if dx * dx + dy * dy + dz * dz < 0.0225 { xs[0] = x; ys[0] = y; zs[0] = z; return }
            if dx * dx + dy * dy + dz * dz > 9 { count = 0 }
        }
        var i = Swift.min(count, n - 1)
        while i >= 1 { xs[i] = xs[i - 1]; ys[i] = ys[i - 1]; zs[i] = zs[i - 1]; i -= 1 }
        xs[0] = x; ys[0] = y; zs[0] = z
        if count < n { count += 1 }
    }

    /// The unlit pipeline (model = identity, tint = white, white texture) is bound by the renderer.
    func draw(_ enc: MTLRenderCommandEncoder, _ frame: Int, _ cam: Camera, _ radius: Float, _ alpha: Float) {
        if count < 3 || alpha <= 0.01 || buffers.isEmpty { return }
        guard let ib = ibo else { return }
        let buf = buffers[frame % buffers.count]
        let verts = buf.contents().bindMemory(to: Float.self, capacity: n * 2 * STRIDE)
        var o = 0
        for i in 0..<n {
            let k = Swift.min(i, count - 1)
            let k2 = Swift.min(k + 1, count - 1)
            let km = Swift.max(k - 1, 0)
            let dx = xs[km] - xs[k2], dy = ys[km] - ys[k2], dz = zs[km] - zs[k2]
            let tx = cam.eye.x - xs[k], ty = cam.eye.y - ys[k], tz = cam.eye.z - zs[k]
            // side = dir x toCam
            var sx = dy * tz - dz * ty, sy = dz * tx - dx * tz, sz = dx * ty - dy * tx
            let sl = (sx * sx + sy * sy + sz * sz).squareRoot().coerceAtLeast(1e-4)
            let t = Float(k) / Float(n - 1)
            let w = radius * 0.85 * (1 - t)
            sx = sx / sl * w; sy = sy / sl * w; sz = sz / sl * w
            let a = (1 - t) * (1 - t) * alpha * (i >= count ? 0 : 1)
            for side in 0...1 {
                let sgn: Float = side == 0 ? -1 : 1
                verts[o] = xs[k] + sx * sgn; verts[o + 1] = ys[k] + sy * sgn - radius * 0.25; verts[o + 2] = zs[k] + sz * sgn
                verts[o + 3] = 0; verts[o + 4] = 1; verts[o + 5] = 0
                verts[o + 6] = Float(side); verts[o + 7] = t
                verts[o + 8] = 1; verts[o + 9] = 1; verts[o + 10] = 1; verts[o + 11] = a
                o += STRIDE
            }
        }
        enc.setVertexBuffer(buf, offset: 0, index: 0)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: (n - 1) * 6, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
    }
}
