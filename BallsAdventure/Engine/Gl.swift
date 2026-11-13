import Foundation
import Metal
import simd

// Port of Kotlin `engine/Gl.kt` (GL helpers → Metal device, runtime shader library, texture upload) plus a
// port of `android.opengl.Matrix` on simd_float4x4 (column-major, like GL float[16]).

/// A sampled texture with its sampler (GL keeps wrap/filter on the texture object; Metal needs both).
final class GTex {
    let tex: MTLTexture
    let sampler: MTLSamplerState
    init(_ tex: MTLTexture, _ sampler: MTLSamplerState) { self.tex = tex; self.sampler = sampler }
}

enum Gl {
    static let device: MTLDevice = {
        guard let d = MTLCreateSystemDefaultDevice() else { fatalError("Metal is not available") }
        return d
    }()
    static let queue: MTLCommandQueue = {
        guard let q = device.makeCommandQueue() else { fatalError("No Metal command queue") }
        q.label = "BallsAdventure"
        return q
    }()

    // MARK: runtime shader library (compiled from `Shaders.source`; no Metal toolchain needed at build time)

    private static let libCond = NSCondition()
    private static var libStarted = false
    private static var lib: MTLLibrary?

    /// Starts compiling the shader library on a background thread (idempotent).
    static func prepareAsync() {
        libCond.lock()
        if libStarted { libCond.unlock(); return }
        libStarted = true
        libCond.unlock()
        DispatchQueue.global(qos: .userInitiated).async {
            let l = compileLibrary()
            libCond.lock(); lib = l; libCond.broadcast(); libCond.unlock()
        }
    }

    private static func compileLibrary() -> MTLLibrary {
        // A precompiled default library wins if the project ever ships one with these functions.
        if let d = device.makeDefaultLibrary(), d.functionNames.contains("lit_vs") { return d }
        let opts = MTLCompileOptions()
        do {
            return try device.makeLibrary(source: Shaders.source, options: opts)
        } catch {
            fatalError("Metal shader compile failed: \(error)")
        }
    }

    static func waitUntilPrepared() {
        prepareAsync()
        libCond.lock()
        while lib == nil { libCond.wait() }
        libCond.unlock()
    }

    static var library: MTLLibrary {
        waitUntilPrepared()
        libCond.lock(); defer { libCond.unlock() }
        return lib!
    }

    // MARK: samplers + upload

    private static let samplerLock = NSLock()
    private static var samplers: [Int: MTLSamplerState] = [:]

    /// GL_LINEAR mag, GL_LINEAR_MIPMAP_LINEAR (or GL_LINEAR) min, GL_REPEAT or GL_CLAMP_TO_EDGE.
    static func sampler(repeat rep: Bool, mipmap: Bool) -> MTLSamplerState {
        let key = (rep ? 1 : 0) | (mipmap ? 2 : 0)
        samplerLock.lock(); defer { samplerLock.unlock() }
        if let s = samplers[key] { return s }
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = mipmap ? .linear : .notMipmapped
        d.sAddressMode = rep ? .repeat : .clampToEdge
        d.tAddressMode = rep ? .repeat : .clampToEdge
        let s = device.makeSamplerState(descriptor: d)!
        samplers[key] = s
        return s
    }

    /// Uploads ARGB pixels. A little-endian ARGB word is B,G,R,A in memory, i.e. exactly `.bgra8Unorm`
    /// (sampled back as rgba), so no swizzle pass is needed. Mipmaps are generated on the GPU like
    /// `glGenerateMipmap`. Safe on any thread; the blit is ordered before later work on `Gl.queue`.
    static func upload(_ tex: TexData, wait: Bool = false) -> GTex {
        let levels = tex.mipmap ? (Int(log2(Double(max(tex.w, tex.h)))) + 1) : 1
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: tex.w, height: tex.h, mipmapped: tex.mipmap)
        d.mipmapLevelCount = levels
        d.usage = .shaderRead
        d.storageMode = .private
        let t = device.makeTexture(descriptor: d)!
        let bytesPerRow = tex.w * 4
        let staging = tex.px.withUnsafeBytes { raw in
            device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)!
        }
        let cb = queue.makeCommandBuffer()!
        let blit = cb.makeBlitCommandEncoder()!
        blit.copy(from: staging, sourceOffset: 0, sourceBytesPerRow: bytesPerRow, sourceBytesPerImage: bytesPerRow * tex.h,
                  sourceSize: MTLSize(width: tex.w, height: tex.h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        if tex.mipmap && levels > 1 { blit.generateMipmaps(for: t) }
        blit.endEncoding()
        cb.commit()
        if wait { cb.waitUntilCompleted() }
        return GTex(t, sampler(repeat: tex.repeat, mipmap: tex.mipmap))
    }

    /// GL clip space (z in [-w, w]) → Metal clip space (z in [0, w]): z' = 0.5 z + 0.5 w.
    static let clipFix = simd_float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0),
                                                SIMD4<Float>(0, 0, 0.5, 0), SIMD4<Float>(0, 0, 0.5, 1)))
}

/// Port of `android.opengl.Matrix` (the subset the engine uses). Matrices are column-major.
enum Matrix {
    @inline(__always)
    static func setIdentityM(_ m: inout simd_float4x4) { m = matrix_identity_float4x4 }

    /// m = m * T(x, y, z)
    @inline(__always)
    static func translateM(_ m: inout simd_float4x4, _ x: Float, _ y: Float, _ z: Float) {
        m.columns.3 += m.columns.0 * x + m.columns.1 * y + m.columns.2 * z
    }

    /// out = m * T(x, y, z)
    @inline(__always)
    static func translateM(_ out: inout simd_float4x4, _ m: simd_float4x4, _ x: Float, _ y: Float, _ z: Float) {
        out.columns.0 = m.columns.0; out.columns.1 = m.columns.1; out.columns.2 = m.columns.2
        out.columns.3 = m.columns.0 * x + m.columns.1 * y + m.columns.2 * z + m.columns.3
    }

    /// m = m * S(x, y, z)
    @inline(__always)
    static func scaleM(_ m: inout simd_float4x4, _ x: Float, _ y: Float, _ z: Float) {
        m.columns.0 *= x; m.columns.1 *= y; m.columns.2 *= z
    }

    /// `Matrix.setRotateM` (degrees, axis normalised unless it is a unit axis).
    static func setRotateM(_ deg: Float, _ x0: Float, _ y0: Float, _ z0: Float) -> simd_float4x4 {
        let a = deg * Float(Double.pi / 180.0)
        let s = Float(sin(Double(a)))
        let c = Float(cos(Double(a)))
        if x0 == 1 && y0 == 0 && z0 == 0 {
            return simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, c, s, 0), SIMD4(0, -s, c, 0), SIMD4(0, 0, 0, 1)))
        } else if x0 == 0 && y0 == 1 && z0 == 0 {
            return simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(0, 0, 0, 1)))
        } else if x0 == 0 && y0 == 0 && z0 == 1 {
            return simd_float4x4(columns: (SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))
        }
        var x = x0, y = y0, z = z0
        let len = Float((Double(x * x + y * y + z * z)).squareRoot())
        if len != 1 { let r = 1 / len; x *= r; y *= r; z *= r }
        let nc = 1 - c
        let xy = x * y, yz = y * z, zx = z * x
        let xs = x * s, ys = y * s, zs = z * s
        return simd_float4x4(columns: (
            SIMD4(x * x * nc + c, xy * nc + zs, zx * nc - ys, 0),
            SIMD4(xy * nc - zs, y * y * nc + c, yz * nc + xs, 0),
            SIMD4(zx * nc + ys, yz * nc - xs, z * z * nc + c, 0),
            SIMD4(0, 0, 0, 1)))
    }

    /// m = m * R(deg, axis)
    @inline(__always)
    static func rotateM(_ m: inout simd_float4x4, _ deg: Float, _ x: Float, _ y: Float, _ z: Float) {
        m = m * setRotateM(deg, x, y, z)
    }

    /// out = m * R(deg, axis)
    @inline(__always)
    static func rotateM(_ out: inout simd_float4x4, _ m: simd_float4x4, _ deg: Float, _ x: Float, _ y: Float, _ z: Float) {
        out = m * setRotateM(deg, x, y, z)
    }

    @inline(__always)
    static func multiplyMM(_ out: inout simd_float4x4, _ lhs: simd_float4x4, _ rhs: simd_float4x4) { out = lhs * rhs }

    private static func length(_ x: Float, _ y: Float, _ z: Float) -> Float { Float(Double(x * x + y * y + z * z).squareRoot()) }

    static func setLookAtM(_ rm: inout simd_float4x4, _ eyeX: Float, _ eyeY: Float, _ eyeZ: Float,
                           _ centerX: Float, _ centerY: Float, _ centerZ: Float, _ upX: Float, _ upY: Float, _ upZ: Float) {
        var fx = centerX - eyeX, fy = centerY - eyeY, fz = centerZ - eyeZ
        let rlf = 1 / length(fx, fy, fz)
        fx *= rlf; fy *= rlf; fz *= rlf
        var sx = fy * upZ - fz * upY
        var sy = fz * upX - fx * upZ
        var sz = fx * upY - fy * upX
        let rls = 1 / length(sx, sy, sz)
        sx *= rls; sy *= rls; sz *= rls
        let ux = sy * fz - sz * fy
        let uy = sz * fx - sx * fz
        let uz = sx * fy - sy * fx
        rm = simd_float4x4(columns: (SIMD4(sx, ux, -fx, 0), SIMD4(sy, uy, -fy, 0), SIMD4(sz, uz, -fz, 0), SIMD4(0, 0, 0, 1)))
        translateM(&rm, -eyeX, -eyeY, -eyeZ)
    }

    static func perspectiveM(_ m: inout simd_float4x4, _ fovy: Float, _ aspect: Float, _ zNear: Float, _ zFar: Float) {
        let f = 1 / Float(tan(Double(fovy) * (Double.pi / 360.0)))
        let rangeReciprocal = 1 / (zNear - zFar)
        m = simd_float4x4(columns: (SIMD4(f / aspect, 0, 0, 0), SIMD4(0, f, 0, 0),
                                    SIMD4(0, 0, (zFar + zNear) * rangeReciprocal, -1),
                                    SIMD4(0, 0, 2 * zFar * zNear * rangeReciprocal, 0)))
    }

    static func orthoM(_ m: inout simd_float4x4, _ left: Float, _ right: Float, _ bottom: Float, _ top: Float, _ near: Float, _ far: Float) {
        let rw = 1 / (right - left), rh = 1 / (top - bottom), rd = 1 / (far - near)
        m = simd_float4x4(columns: (SIMD4(2 * rw, 0, 0, 0), SIMD4(0, 2 * rh, 0, 0), SIMD4(0, 0, -2 * rd, 0),
                                    SIMD4(-(right + left) * rw, -(top + bottom) * rh, -(far + near) * rd, 1)))
    }
}
