import Foundation
import GameKit

/// Track centerline sampled every [DS] metres. yaw = 0 means forward is -Z; right is +X.
/// Port of Kotlin `game/Track.kt` (Float maths in the same order; sin/cos go through Double like the JVM).
final class Track {
    static let DS: Float = 0.25

    /// Raw samples (read-only outside; exposed for the renderer and the golden tests).
    private(set) var xs: [Float] = []
    private(set) var ys: [Float] = []
    private(set) var zs: [Float] = []
    private(set) var yaws: [Float] = []
    private(set) var n = 0

    init() {
        xs.reserveCapacity(1024); ys.reserveCapacity(1024); zs.reserveCapacity(1024); yaws.reserveCapacity(1024)
    }

    var length: Float { Float((n - 1).coerceAtLeast(0)) * Track.DS }
    var endYaw: Float { n == 0 ? 0 : yaws[n - 1] }
    var endY: Float { n == 0 ? 0 : ys[n - 1] }

    func start(_ x: Float, _ y: Float, _ z: Float, _ yaw: Float) {
        n = 0
        xs.removeAll(keepingCapacity: true); ys.removeAll(keepingCapacity: true)
        zs.removeAll(keepingCapacity: true); yaws.removeAll(keepingCapacity: true)
        push(x, y, z, yaw)
    }

    private func push(_ x: Float, _ y: Float, _ z: Float, _ yaw: Float) {
        xs.append(x); ys.append(y); zs.append(z); yaws.append(yaw); n += 1
    }

    private static let PI_F = Float(Double.pi) // Kotlin `Math.PI.toFloat()` (Swift's Float.pi rounds toward zero)

    /// Extends the path by [len] metres turning by [turn] radians in total (smooth curvature profile)
    /// and changing height by [dy]. [linearRise] makes the height change linear (ramps).
    func extend(_ len: Float, _ turn: Float, _ dy: Float, _ linearRise: Bool = false) {
        let steps = Kt.toInt(len / Track.DS).coerceAtLeast(1)
        let y0 = ys[n - 1]
        var yaw = yaws[n - 1]
        var x = xs[n - 1]; var z = zs[n - 1]
        let fsteps = Float(steps)
        // curvature profile: sin^2 so curvature is zero at both ends -> smooth joins
        var norm: Float = 0
        for i in 0..<steps { let t = (Float(i) + 0.5) / fsteps; let sv = Kt.sin(t * Track.PI_F); norm += sv * sv }
        for i in 0..<steps {
            let t = (Float(i) + 0.5) / fsteps
            let sv = Kt.sin(t * Track.PI_F)
            yaw += turn * (sv * sv) / norm
            x += Kt.sin(yaw) * Track.DS
            z -= Kt.cos(yaw) * Track.DS
            let tt = (Float(i) + 1) / fsteps
            let h = linearRise ? tt : tt * tt * (3 - 2 * tt)
            push(x, y0 + dy * h, z, yaw)
        }
    }

    @inline(__always)
    private func lerpAt(_ arr: [Float], _ s: Float) -> Float {
        if n == 0 { return 0 }
        let f = (s / Track.DS).coerceIn(0, Float(n - 1))
        let i = Kt.toInt(f.rounded(.down)).coerceAtMost(n - 2).coerceAtLeast(0)
        if n == 1 { return arr[0] }
        let t = f - Float(i)
        return arr[i] + (arr[i + 1] - arr[i]) * t
    }

    func x(_ s: Float) -> Float { s > length ? xs[n - 1] + Kt.sin(yaws[n - 1]) * (s - length) : lerpAt(xs, s) }
    func z(_ s: Float) -> Float { s > length ? zs[n - 1] - Kt.cos(yaws[n - 1]) * (s - length) : lerpAt(zs, s) }
    func y(_ s: Float) -> Float { lerpAt(ys, s) }
    func yaw(_ s: Float) -> Float { lerpAt(yaws, s) }

    /// dy/ds
    func slope(_ s: Float) -> Float { (y(s + Track.DS) - y(s - Track.DS)) / (2 * Track.DS) }

    /// dyaw/ds (positive = turning right).
    func curvature(_ s: Float) -> Float { (yaw(s + Track.DS) - yaw(s - Track.DS)) / (2 * Track.DS) }

    /// World position of track-space point (s, u) at height y. Writes into out[0..2].
    func world(_ s: Float, _ u: Float, _ out: inout [Float]) {
        let yw = yaw(s)
        out[0] = x(s) + Kt.cos(yw) * u
        out[1] = y(s)
        out[2] = z(s) + Kt.sin(yw) * u
    }

    /// Same as `world(s, u, out)` for SIMD callers (renderer).
    func world(_ s: Float, _ u: Float, _ out: inout SIMD3<Float>) {
        let yw = yaw(s)
        out.x = x(s) + Kt.cos(yw) * u
        out.y = y(s)
        out.z = z(s) + Kt.sin(yw) * u
    }

    /// Returning variant of `world(s, u, out)`.
    func world(_ s: Float, _ u: Float) -> SIMD3<Float> {
        var o = SIMD3<Float>(0, 0, 0)
        world(s, u, &o)
        return o
    }
}
