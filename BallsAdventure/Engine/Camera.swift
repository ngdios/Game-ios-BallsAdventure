import Foundation
import simd
import GameKit

// Port of Kotlin `engine/Camera.kt`: chase camera, home drift (ATTRACT), finish orbit (WON),
// splash cam (FALLING/FAILED) and the store close-up spin (STORE). Matrices are GL-style; the renderer
// converts them to Metal clip space.

final class Camera {
    var eye = SIMD3<Float>(0, 0, 0)
    var target = SIMD3<Float>(0, 0, 0)
    var fov: Float = 58
    var view = matrix_identity_float4x4
    var proj = matrix_identity_float4x4
    var viewProj = matrix_identity_float4x4
    var reflViewProj = matrix_identity_float4x4
    private let refl: simd_float4x4 = {
        var m = matrix_identity_float4x4; m.columns.1.y = -1; return m
    }()

    private var yaw: Float = 0
    private var camY: Float = 5
    private var initialized = false
    private var shake: Float = 0
    private var orbit: Float = 0
    private var storeBlend: Float = 0
    private var time: Float = 0
    private var center = SIMD3<Float>(0, 0, 0)

    func addShake(_ a: Float) { shake = (shake + a).coerceAtMost(0.5) }
    func snap() { initialized = false }

    func update(_ w: GameWorld, _ dt: Float, _ aspect: Float) {
        guard let l = w.level else { return }
        let b = w.ball
        let tr = l.track
        time += dt
        let targetYaw = tr.yaw(b.s + 2)
        if !initialized { yaw = targetYaw; camY = b.y; initialized = true; storeBlend = w.state == .STORE ? 1 : 0 }
        let ky = 1 - Kt.exp(-4.5 * dt)
        yaw += (targetYaw - yaw) * ky
        let kh = 1 - Kt.exp(-(b.grounded ? 5 : 2.2) * dt)
        if w.state != .FALLING && w.state != .FAILED { camY += (b.y - camY) * kh }
        storeBlend += ((w.state == .STORE ? 1 : 0) - storeBlend) * (1 - Kt.exp(-5 * dt))

        let fx = Kt.sin(yaw), fz = -Kt.cos(yaw)
        let rx = Kt.cos(yaw), rz = Kt.sin(yaw)
        tr.world(b.s, b.u * 0.72, &center)
        var dist = 5.4 + (b.vs - 6).coerceAtLeast(0) * 0.12
        var height: Float = 2.75
        var ex: Float, ey: Float, ez: Float
        var tx: Float, ty: Float, tz: Float
        let bx = b.pos[0], by = b.pos[1], bz = b.pos[2]
        switch w.state {
        case .ATTRACT:
            let sway = Kt.sin(time * 0.35) * 1.6
            dist = 5.6; height = 2.4 + Kt.sin(time * 0.23) * 0.3
            ex = center.x - fx * dist + rx * sway; ey = camY + height; ez = center.z - fz * dist + rz * sway
            tx = bx + fx * 2.5; ty = camY + 0.3; tz = bz + fz * 2.5
        case .WON:
            if w.stateTime > 0.6 { orbit += dt * 0.55 }
            let a = orbit
            let ox = -fx * Kt.cos(a) + rx * Kt.sin(a), oz = -fz * Kt.cos(a) + rz * Kt.sin(a)
            let d = 5.2 + (w.stateTime * 0.4).coerceAtMost(1.5)
            ex = bx + ox * d; ey = camY + 2.2; ez = bz + oz * d
            tx = bx; ty = by + 0.4; tz = bz
        case .FALLING, .FAILED:
            ex = eye.x; ey = eye.y; ez = eye.z
            tx = bx; ty = by; tz = bz
            let k = 1 - Kt.exp(-6 * dt)
            tx = target.x + (tx - target.x) * k; ty = target.y + (ty - target.y) * k; tz = target.z + (tz - target.z) * k
        default:
            orbit = 0
            ex = center.x - fx * dist; ey = camY + height; ez = center.z - fz * dist
            tx = center.x + fx * 3.2; ty = camY + 0.15; tz = center.z + fz * 3.2
        }
        if storeBlend > 0.001 {
            let sx = bx - fx * 4.6
            let sy = by + 1.2
            let sz = bz - fz * 4.6
            let stx = bx, sty = by - 0.42, stz = bz
            ex += (sx - ex) * storeBlend; ey += (sy - ey) * storeBlend; ez += (sz - ez) * storeBlend
            tx += (stx - tx) * storeBlend; ty += (sty - ty) * storeBlend; tz += (stz - tz) * storeBlend
        }
        // keep the camera above the water
        if ey < 0.8 { ey = 0.8 }
        if shake > 0.001 {
            ex += (Noise.n1(time * 31, 1) * shake) * 0.25
            ey += (Noise.n1(time * 29, 2) * shake) * 0.25
            shake *= Kt.exp(-7 * dt)
        }
        eye = SIMD3(ex, ey, ez)
        target = SIMD3(tx, ty, tz)

        let boost = (b.boost / 1.6).coerceIn(0, 1)
        let wantFov = 58 + (b.vs - 6).coerceIn(0, 6) * 0.8 + boost * 7 - storeBlend * 8
        fov += (wantFov - fov) * (1 - Kt.exp(-3 * dt))
        Matrix.setLookAtM(&view, ex, ey, ez, tx, ty, tz, 0, 1, 0)
        Matrix.perspectiveM(&proj, fov, aspect, 0.2, 900)
        viewProj = proj * view
        reflViewProj = proj * (view * refl)
    }
}
