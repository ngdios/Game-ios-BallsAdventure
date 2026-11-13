import Foundation
import Metal
import MetalKit
import QuartzCore
import simd
import GameKit

// Port of Kotlin `engine/GameRenderer.kt` (GLSurfaceView.Renderer → MTKViewDelegate).
// Pass order per frame, exactly as Android: shadow map (texel-snapped light matrix) → planar reflection
// (mirrored camera, clip plane, cheaper lit variant) → main pass (ball, chunks by material, dynamic obstacles,
// coins, birds, mountains, water, sky at max depth, then foam / contact shadow / ripples / trail / particles).
// GL uniform state is mirrored per program (LitU structs that persist across draws and frames) and sent with
// setVertexBytes/setFragmentBytes, so there are no per-frame allocations.

/// Per-material shading parameters for the lit shader.
private struct MatParams {
    var spec: Float = 0.1, gloss: Float = 24, bump: Float = 0, translucent: Float = 0
    var wet: Float = 0, emissive: Float = 0, wind: Float = 0, alphaTest: Float = -1
    var cull = true, castShadow = true
}

/// Mirrors one GL program's uniform storage + its Metal pipelines (main pass = MSAA, reflection pass = 1×).
private final class Program {
    var u = LitU()
    var main: MTLRenderPipelineState?
    var refl: MTLRenderPipelineState?
}

final class GameRenderer: NSObject, MTKViewDelegate {
    private let ctl: GameController
    let msaa: Bool
    private let sampleCount: Int

    // ---- pipelines ------------------------------------------------------------------------------
    private let lit = Program()
    private let litSimple = Program()
    private let ballShader = Program()
    private var pDepth: MTLRenderPipelineState!
    private var pDepthAlpha: MTLRenderPipelineState!
    private var pSkyMain: MTLRenderPipelineState!
    private var pSkyRefl: MTLRenderPipelineState!
    private var pWater: MTLRenderPipelineState!
    private var pUnlit: MTLRenderPipelineState!
    private var pPoints: MTLRenderPipelineState!
    private var dsWrite: MTLDepthStencilState!
    private var dsNoWrite: MTLDepthStencilState!

    private var depthU = DepthU()
    private var skyU = SkyU()
    private var waterU = WaterU()
    private var unlitU = UnlitU()
    private var pointU = PointU()

    // ---- textures -------------------------------------------------------------------------------
    private var tex = [GTex?](repeating: nil, count: Mat.allCases.count)
    private var texWater: GTex!
    private var texClouds: GTex!
    private var texBlob: GTex!
    private var texWhite: GTex!
    private var texBall: GTex?
    private var texBallN: GTex?
    private var ballTexId = -1
    private var pendingBallId = -1
    private var dummyDepth: MTLTexture!

    // ---- meshes ---------------------------------------------------------------------------------
    private var skyMesh: Mesh!
    private var waterMesh: Mesh!
    private var mountainMesh: Mesh!
    private var ballMesh: Mesh!
    private var coinMesh: Mesh!
    private var quadMesh: Mesh!
    private var birdMesh: Mesh!

    fileprivate final class GpuChunk {
        let s0: Float, s1: Float, cx: Float, cy: Float, cz: Float, r: Float
        let parts: [Mesh?]
        init(_ s0: Float, _ s1: Float, _ cx: Float, _ cy: Float, _ cz: Float, _ r: Float, _ parts: [Mesh?]) {
            self.s0 = s0; self.s1 = s1; self.cx = cx; self.cy = cy; self.cz = cz; self.r = r; self.parts = parts
        }
    }
    fileprivate final class GpuDyn {
        let obj: DynObj
        let mesh: Mesh
        var model = matrix_identity_float4x4
        var visible = false
        init(_ obj: DynObj, _ mesh: Mesh) { self.obj = obj; self.mesh = mesh }
    }
    /// GPU side of a LevelGeometry, built on the loader thread.
    fileprivate final class GpuGeometry {
        let chunks: [GpuChunk]
        let dyns: [GpuDyn]
        let coinPos: [SIMD3<Float>]
        init(_ chunks: [GpuChunk], _ dyns: [GpuDyn], _ coinPos: [SIMD3<Float>]) { self.chunks = chunks; self.dyns = dyns; self.coinPos = coinPos }
    }

    private var geometry: LevelGeometry?
    private var chunks: [GpuChunk] = []
    private var dyns: [GpuDyn] = []
    private var coinPos: [SIMD3<Float>] = []

    // ---- targets --------------------------------------------------------------------------------
    private var width = 1
    private var height = 1
    private var fboTex: MTLTexture?
    private var fboDepth: MTLTexture?
    private var fboW = 0
    private var fboH = 0
    private var msaaColor: MTLTexture?
    private var mainDepth: MTLTexture?
    private var targetsW = 0
    private var targetsH = 0

    // shadow map
    private var shadowTex: MTLTexture?
    private var shadowSize = 0
    private var lightMat = matrix_identity_float4x4
    private var shadowMat = matrix_identity_float4x4
    private var lightView = matrix_identity_float4x4
    private var lightProj = matrix_identity_float4x4
    /// GL bias matrix with v flipped for Metal's top-left texture origin.
    private let biasMat = simd_float4x4(columns: (SIMD4<Float>(0.5, 0, 0, 0), SIMD4<Float>(0, -0.5, 0, 0),
                                                 SIMD4<Float>(0, 0, 0.5, 0), SIMD4<Float>(0.5, 0.5, 0.5, 1)))
    private var shadowsThisFrame = false
    private var shadowCenter = SIMD3<Float>(0, 0, 0)
    private let shadowRange: Float = 24

    private var lastTime: CFTimeInterval = 0
    private let identity = matrix_identity_float4x4
    private var visibleChunk = [Bool](repeating: false, count: 1024)
    private var chunkNear = [Bool](repeating: false, count: 1024)

    private let params: [MatParams] = {
        var p = [MatParams](repeating: MatParams(), count: Mat.allCases.count)
        p[Mat.PLANK.rawValue] = MatParams(spec: 0.18, gloss: 26, bump: 0.010)
        p[Mat.WOOD.rawValue] = MatParams(spec: 0.12, gloss: 20, bump: 0.012, wet: 1)
        p[Mat.METAL.rawValue] = MatParams(spec: 1.0, gloss: 60, bump: 0.002, wet: 0.5)
        p[Mat.ROCK.rawValue] = MatParams(spec: 0.08, gloss: 16, bump: 0.045, wet: 1)
        p[Mat.TRUNK.rawValue] = MatParams(spec: 0.05, gloss: 12, bump: 0.03, wet: 0.6, wind: 0.6)
        p[Mat.FROND.rawValue] = MatParams(spec: 0.25, gloss: 30, translucent: 0.9, wind: 0.6, alphaTest: 0.5, cull: false)
        p[Mat.SAND.rawValue] = MatParams(spec: 0.04, gloss: 8, bump: 0.006, wet: 0.5)
        p[Mat.CHECKER.rawValue] = MatParams(spec: 0.2, gloss: 20, cull: false)
        p[Mat.WHITE.rawValue] = MatParams(spec: 0.35, gloss: 32, wind: 0.45, cull: false)
        p[Mat.BOOSTER.rawValue] = MatParams(spec: 0.3, gloss: 30, emissive: 0.65, castShadow: false)
        p[Mat.BOUNCE.rawValue] = MatParams(spec: 0.5, gloss: 40, castShadow: false)
        p[Mat.PAINT.rawValue] = MatParams(spec: 0.3, gloss: 32, bump: 0.006, wet: 0.3)
        p[Mat.GLOW.rawValue] = MatParams(spec: 0, gloss: 8, emissive: 1.4, castShadow: false)
        p[Mat.FOAM.rawValue] = MatParams(castShadow: false)
        return p
    }()

    // auto quality: 0 = 85% res + shadows + reflections, 1 = 80% res + shadows + reflections, 2 = 75% res + reflections, 3 = 70% res only
    private var frameAccum: Float = 0
    private var frameCount = 0
    private var qCount = 0
    private var runTime: Float = 0
    private(set) var autoLevel = 0
    private var fastWindows = 0
    private var sparkAccum: Float = 0

    private var appliedReflection = -1
    private var appliedScale: Float = 0
    private var appliedShadow = -1

    // ---- frame state ----------------------------------------------------------------------------
    private var ready = false
    private var setupStarted = false
    private let inFlight = DispatchSemaphore(value: FRAMES_IN_FLIGHT)
    private var frameIndex = 0
    private var enc: MTLRenderCommandEncoder!
    private let rpShadow = MTLRenderPassDescriptor()
    private let rpRefl = MTLRenderPassDescriptor()
    private let rpMain = MTLRenderPassDescriptor()
    private var inReflection = false
    private var contentScale: Float = 1

    /// Debug-only feature switches (Android: `adb shell setprop debug.balls.flags <bits>`); here the launch
    /// argument `-debug.balls.flags <bits>`. 0 in normal runs.
    private let dbg: Int = UserDefaults.standard.integer(forKey: "debug.balls.flags")
    @inline(__always) private func off(_ bit: Int) -> Bool { dbg & bit != 0 }

    private static let MAIN_ORDER: [Mat] = [.PLANK, .WOOD, .PAINT, .METAL, .WHITE, .CHECKER, .BOUNCE, .BOOSTER, .GLOW, .TRUNK, .ROCK, .SAND, .FROND]
    private static let REFL_ORDER: [Mat] = [.PLANK, .WOOD, .TRUNK, .ROCK, .SAND, .FROND]
    private static let SHADOW_ORDER: [Mat] = [.PLANK, .WOOD, .PAINT, .METAL, .WHITE, .CHECKER, .TRUNK, .ROCK, .FROND]

    #if targetEnvironment(simulator)
    private static let transientStorage: MTLStorageMode = .private
    #else
    private static let transientStorage: MTLStorageMode = .memoryless
    #endif

    init(_ ctl: GameController, msaa: Bool) {
        self.ctl = ctl
        self.msaa = msaa
        sampleCount = msaa && Gl.device.supportsTextureSampleCount(4) ? 4 : 1
        super.init()
        startSetup()
    }

    // ---- setup (Kotlin onSurfaceCreated): runs on a background thread, never blocks the UI ------------

    private func startSetup() {
        if setupStarted { return }
        setupStarted = true
        let firstBall = ctl.ballId
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            TextureCache.warmUp()
            buildPipelines()
            tex[Mat.PLANK.rawValue] = Gl.upload(TextureCache.planks)
            tex[Mat.WOOD.rawValue] = Gl.upload(TextureCache.darkWood)
            tex[Mat.METAL.rawValue] = Gl.upload(TextureCache.metal)
            tex[Mat.ROCK.rawValue] = Gl.upload(TextureCache.rock)
            tex[Mat.TRUNK.rawValue] = Gl.upload(TextureCache.trunk)
            tex[Mat.FROND.rawValue] = Gl.upload(TextureCache.frond)
            tex[Mat.SAND.rawValue] = Gl.upload(TextureCache.sand)
            tex[Mat.CHECKER.rawValue] = Gl.upload(TextureCache.checker)
            texWhite = Gl.upload(TextureCache.white)
            tex[Mat.WHITE.rawValue] = texWhite
            tex[Mat.GLOW.rawValue] = texWhite
            tex[Mat.BOOSTER.rawValue] = Gl.upload(TextureCache.booster)
            tex[Mat.BOUNCE.rawValue] = Gl.upload(TextureCache.bounce)
            tex[Mat.PAINT.rawValue] = Gl.upload(TextureCache.paint)
            tex[Mat.FOAM.rawValue] = Gl.upload(TextureCache.foam)
            texWater = Gl.upload(TextureCache.water)
            texClouds = Gl.upload(TextureCache.clouds)
            texBlob = Gl.upload(TextureCache.blob)
            let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth16Unorm, width: 1, height: 1, mipmapped: false)
            dd.usage = [.shaderRead, .renderTarget]; dd.storageMode = .private
            dummyDepth = Gl.device.makeTexture(descriptor: dd)
            clearDepthTexture(dummyDepth)

            let sky = MeshBuilder(512); sky.sphere(1, 24, 14); skyMesh = Mesh(sky.build())
            let wm = MeshBuilder(8)
            do {
                let a = wm.vert(-1200, 0, -1200, 0, 1, 0, 0, 0), b = wm.vert(1200, 0, -1200, 0, 1, 0, 1, 0)
                let c = wm.vert(1200, 0, 1200, 0, 1, 0, 1, 1), d = wm.vert(-1200, 0, 1200, 0, 1, 0, 0, 1)
                wm.quad(a, d, c, b)
            }
            waterMesh = Mesh(wm.build())
            mountainMesh = Mesh(LevelMesh.mountains(17))
            let bm = MeshBuilder(2048); bm.sphere(Phys.R, 48, 32); ballMesh = Mesh(bm.build())
            coinMesh = Mesh(GameRenderer.buildCoin())
            birdMesh = Mesh(GameRenderer.buildBird())
            let qm = MeshBuilder(8)
            do {
                let a = qm.vert(-0.5, 0, -0.5, 0, 1, 0, 0, 0), b = qm.vert(0.5, 0, -0.5, 0, 1, 0, 1, 0)
                let c = qm.vert(0.5, 0, 0.5, 0, 1, 0, 1, 1), d = qm.vert(-0.5, 0, 0.5, 0, 1, 0, 0, 1)
                qm.quad(a, d, c, b)
            }
            quadMesh = Mesh(qm.build())
            ctl.effects.initGl()
            ctl.trail.initGl()
            // the selected ball's skin is part of the first frame (Android generates it on the GL thread)
            _ = BallSkins.skin(firstBall)
            DispatchQueue.main.async { [self] in
                ready = true
                lastTime = 0
                appliedReflection = -1
                appliedShadow = -1
                ctl.view?.requestRender()
            }
        }
    }

    private func clearDepthTexture(_ t: MTLTexture) {
        let rp = MTLRenderPassDescriptor()
        rp.depthAttachment.texture = t
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 1
        rp.depthAttachment.storeAction = .store
        let cb = Gl.queue.makeCommandBuffer()!
        cb.makeRenderCommandEncoder(descriptor: rp)?.endEncoding()
        cb.commit()
    }

    private func meshVertexDescriptor() -> MTLVertexDescriptor {
        let vd = MTLVertexDescriptor()
        vd.attributes[0].format = .float3; vd.attributes[0].offset = 0; vd.attributes[0].bufferIndex = 0
        vd.attributes[1].format = .float3; vd.attributes[1].offset = 12; vd.attributes[1].bufferIndex = 0
        vd.attributes[2].format = .float2; vd.attributes[2].offset = 24; vd.attributes[2].bufferIndex = 0
        vd.attributes[3].format = .float4; vd.attributes[3].offset = 32; vd.attributes[3].bufferIndex = 0
        vd.layouts[0].stride = STRIDE * 4
        return vd
    }

    private func buildPipelines() {
        let lib = Gl.library
        let dev = Gl.device
        let vd = meshVertexDescriptor()
        func fn(_ name: String) -> MTLFunction { lib.makeFunction(name: name)! }
        func litFs(_ simple: Bool) -> MTLFunction {
            let cv = MTLFunctionConstantValues()
            var s = simple
            cv.setConstantValue(&s, type: .bool, index: 0)
            return try! lib.makeFunction(name: "lit_fs", constantValues: cv)
        }
        func pipe(_ vs: String, _ fs: MTLFunction?, samples: Int, blend: Bool = false, color: Bool = true,
                  depth: MTLPixelFormat = .depth32Float, vdesc: MTLVertexDescriptor? = nil) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = fn(vs)
            d.fragmentFunction = fs
            d.vertexDescriptor = vdesc ?? vd
            d.rasterSampleCount = samples
            if color {
                d.colorAttachments[0].pixelFormat = .bgra8Unorm
                if blend {
                    let c = d.colorAttachments[0]!
                    c.isBlendingEnabled = true
                    c.rgbBlendOperation = .add; c.alphaBlendOperation = .add
                    c.sourceRGBBlendFactor = .sourceAlpha; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    c.sourceAlphaBlendFactor = .sourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            d.depthAttachmentPixelFormat = depth
            return try! dev.makeRenderPipelineState(descriptor: d)
        }
        let n = sampleCount
        lit.main = pipe("lit_vs", litFs(false), samples: n)
        litSimple.refl = pipe("lit_vs", litFs(true), samples: 1)
        let ballFs = fn("ball_fs")
        ballShader.main = pipe("lit_vs", ballFs, samples: n)
        ballShader.refl = pipe("lit_vs", ballFs, samples: 1)
        pDepth = pipe("depth_vs", nil, samples: 1, color: false, depth: .depth16Unorm)
        pDepthAlpha = pipe("depth_vs", fn("depth_fs"), samples: 1, color: false, depth: .depth16Unorm)
        let skyFs = fn("sky_fs")
        pSkyMain = pipe("sky_vs", skyFs, samples: n)
        pSkyRefl = pipe("sky_vs", skyFs, samples: 1)
        pWater = pipe("water_vs", fn("water_fs"), samples: n)
        pUnlit = pipe("unlit_vs", fn("unlit_fs"), samples: n, blend: true)
        let pvd = MTLVertexDescriptor()
        pvd.attributes[0].format = .float3; pvd.attributes[0].offset = 0; pvd.attributes[0].bufferIndex = 0
        pvd.attributes[1].format = .float4; pvd.attributes[1].offset = 12; pvd.attributes[1].bufferIndex = 0
        pvd.attributes[2].format = .float; pvd.attributes[2].offset = 28; pvd.attributes[2].bufferIndex = 0
        pvd.layouts[0].stride = 32
        pPoints = pipe("point_vs", fn("point_fs"), samples: n, blend: true, vdesc: pvd)
        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .lessEqual
        ds.isDepthWriteEnabled = true
        dsWrite = dev.makeDepthStencilState(descriptor: ds)
        ds.isDepthWriteEnabled = false
        dsNoWrite = dev.makeDepthStencilState(descriptor: ds)
    }

    private static func buildCoin() -> MeshData {
        let b = MeshBuilder(1024)
        let r: Float = 0.32, h: Float = 0.035
        b.color(1, 0.78, 0.2)
        b.rotate(90, 1, 0, 0)
        // body and raised rim
        b.cylinder(r, r, -h, h, 28, caps: false)
        b.color(1, 0.85, 0.32)
        b.disc(r - 0.035, h * 0.6, 28, true)
        b.disc(r - 0.035, -h * 0.6, 28, false)
        b.color(1, 0.8, 0.24)
        for side: Float in [-1, 1] {
            // rim ring
            let base = b.vertexCount
            for i in 0...28 {
                let a = Float(i) / 28 * 6.2832
                let c = Kt.cos(a), s = Kt.sin(a)
                b.vert(c * r, side * h, s * r, c * 0.3, side, s * 0.3, 0, 0)
                b.vert(c * (r - 0.035), side * h * 0.6, s * (r - 0.035), -c * 0.5, side, -s * 0.5, 0, 0)
            }
            for i in 0..<28 {
                let a0 = base + i * 2
                if side > 0 { b.quad(a0, a0 + 1, a0 + 3, a0 + 2) } else { b.quad(a0, a0 + 2, a0 + 3, a0 + 1) }
            }
            // embossed star
            b.color(1, 0.93, 0.55)
            let y0 = side * h * 0.6, y1 = side * (h * 0.6 + 0.022)
            let outer: Float = 0.17, inner: Float = 0.075
            let pts: [SIMD2<Float>] = (0..<10).map { i in
                let a = -1.5708 + Float(i) * 0.6283
                let rr = i % 2 == 0 ? outer : inner
                return SIMD2(Kt.cos(a) * rr, Kt.sin(a) * rr)
            }
            let c0 = b.vert(0, y1, 0, 0, side, 0, 0.5, 0.5)
            let start = b.vertexCount
            for p in pts { b.vert(p.x, y1, p.y, 0, side, 0, 0.5, 0.5) }
            for i in 0..<10 {
                let a = start + i, bb = start + (i + 1) % 10
                if side > 0 { b.tri(c0, bb, a) } else { b.tri(c0, a, bb) }
            }
            for i in 0..<10 {
                let p0 = pts[i], p1 = pts[(i + 1) % 10]
                let nx = (p1.y - p0.y), nz = -(p1.x - p0.x)
                let l = Kt.sqrt(nx * nx + nz * nz)
                let i0 = b.vert(p0.x, y0, p0.y, nx / l, 0, nz / l, 0, 0)
                let i1 = b.vert(p1.x, y0, p1.y, nx / l, 0, nz / l, 0, 0)
                let i2 = b.vert(p1.x, y1, p1.y, nx / l, 0, nz / l, 0, 0)
                let i3 = b.vert(p0.x, y1, p0.y, nx / l, 0, nz / l, 0, 0)
                if side > 0 { b.quad(i0, i3, i2, i1) } else { b.quad(i0, i1, i2, i3) }
            }
            b.color(1, 0.8, 0.24)
        }
        return b.build()
    }

    private static func buildBird() -> MeshData {
        let b = MeshBuilder(64)
        b.color(0.96, 0.96, 0.95)
        b.identity().scale(0.18, 0.12, 0.5); b.sphere(1, 8, 6)
        for side: Float in [-1, 1] {
            b.color(0.95, 0.95, 0.95, 0.6)
            let root0 = b.vert(side * 0.1, 0, -0.15, 0, 1, 0, 0, 0)
            let root1 = b.vert(side * 0.1, 0, 0.2, 0, 1, 0, 0, 0)
            b.color(0.85, 0.86, 0.88, 0.2)
            let mid = b.vert(side * 0.65, 0.12, 0.02, 0, 1, 0, 0, 0)
            b.color(0.25, 0.25, 0.28, 0)
            let tip = b.vert(side * 1.15, -0.05, 0.18, 0, 1, 0, 0, 0)
            b.tri(root0, mid, root1); b.tri(root1, mid, tip)
        }
        return b.build()
    }

    // ---- surface (Kotlin onSurfaceChanged) ------------------------------------------------------------

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        #if canImport(UIKit)
        contentScale = Float(view.contentScaleFactor)
        #endif
        onSurfaceChanged(Int(size.width), Int(size.height))
    }

    func onSurfaceChanged(_ w: Int, _ h: Int) {
        width = Swift.max(1, w); height = Swift.max(1, h)
        // Android hands the steering code the (render-scaled) surface size in pixels while touches arrive in
        // full-resolution pixels. The iOS UI sends touch deltas in points, so the same ratio is points × scale.
        let s = Swift.max(contentScale, 1)
        ctl.world.input.screenW = Float(width) / s
        ctl.world.input.screenH = Float(height) / s
        appliedReflection = -1
    }

    private func ensureTargets() {
        if targetsW == width && targetsH == height && (sampleCount == 1 || msaaColor != nil) && mainDepth != nil { return }
        targetsW = width; targetsH = height
        if sampleCount > 1 {
            let c = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            c.textureType = .type2DMultisample
            c.sampleCount = sampleCount
            c.usage = .renderTarget
            c.storageMode = GameRenderer.transientStorage
            msaaColor = Gl.device.makeTexture(descriptor: c)
        } else {
            msaaColor = nil
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        if sampleCount > 1 { d.textureType = .type2DMultisample; d.sampleCount = sampleCount }
        d.usage = .renderTarget
        d.storageMode = GameRenderer.transientStorage
        mainDepth = Gl.device.makeTexture(descriptor: d)
    }

    private func createFbo(_ level: Int) {
        fboTex = nil; fboDepth = nil
        if level >= 2 { return }
        let div = level == 0 ? 2 : 3
        fboW = Swift.max(64, width / div); fboH = Swift.max(64, height / div)
        let c = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: fboW, height: fboH, mipmapped: false)
        c.usage = [.renderTarget, .shaderRead]
        c.storageMode = .private
        fboTex = Gl.device.makeTexture(descriptor: c)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: fboW, height: fboH, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = GameRenderer.transientStorage
        fboDepth = Gl.device.makeTexture(descriptor: d)
        if fboTex == nil || fboDepth == nil { fboTex = nil; fboDepth = nil }
    }

    private func createShadowMap(_ size: Int) {
        shadowTex = nil
        shadowSize = size
        if size == 0 { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth16Unorm, width: size, height: size, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        shadowTex = Gl.device.makeTexture(descriptor: d)
        if shadowTex == nil { shadowSize = 0 }
    }

    private func effectiveReflection() -> Int {
        if off(2048) { return 0 }
        if off(4096) { return 0 }
        if off(8192) { return 2 }
        switch ctl.quality {
        case 1: return 2
        case 2: return 0
        default: return autoLevel <= 2 ? 1 : 2
        }
    }

    private func effectiveShadow() -> Int {
        if off(2048) { return 1024 }
        if off(4096) || off(8192) { return 0 }
        switch ctl.quality {
        case 1: return 0
        case 2: return 1024
        default: return autoLevel <= 1 ? 1024 : 0
        }
    }

    // ---- geometry -----------------------------------------------------------------------------------

    /// Builds the GPU buffers + culling bounds for a level (loader thread; Android does this on the GL thread).
    static func prepareGpu(_ g: LevelGeometry) {
        if g.gpu != nil { return }
        var chunks = [GpuChunk]()
        for c in g.chunks {
            var parts = [Mesh?](repeating: nil, count: Mat.allCases.count)
            var minX = Float.greatestFiniteMagnitude, minY = Float.greatestFiniteMagnitude, minZ = Float.greatestFiniteMagnitude
            var maxX = -Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude, maxZ = -Float.greatestFiniteMagnitude
            var any = false
            for (m, d) in c.parts {
                parts[m.rawValue] = Mesh(d)
                any = true
                minX = Kt.min(minX, d.cx - d.radius); maxX = Kt.max(maxX, d.cx + d.radius)
                minY = Kt.min(minY, d.cy - d.radius); maxY = Kt.max(maxY, d.cy + d.radius)
                minZ = Kt.min(minZ, d.cz - d.radius); maxZ = Kt.max(maxZ, d.cz + d.radius)
            }
            if !any { continue }
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, cz = (minZ + maxZ) / 2
            let r = ((maxX - cx) * (maxX - cx) + (maxY - cy) * (maxY - cy) + (maxZ - cz) * (maxZ - cz)).squareRoot() * 0.75
            chunks.append(GpuChunk(c.s0, c.s1, cx, cy, cz, r, parts))
        }
        var cache = [ObjectIdentifier: Mesh]()
        var dyns = [GpuDyn]()
        for d in g.dyn {
            let key = ObjectIdentifier(d.data)
            let mesh: Mesh
            if let m = cache[key] { mesh = m } else { mesh = Mesh(d.data); cache[key] = mesh }
            dyns.append(GpuDyn(d, mesh))
        }
        let coins = g.level.coins
        var pos = [SIMD3<Float>]()
        pos.reserveCapacity(coins.count)
        for c in coins {
            let p = g.level.track.world(c.s, c.u)
            pos.append(SIMD3(p.x, c.y, p.z))
        }
        g.gpu = GpuGeometry(chunks, dyns, pos)
    }

    func installGeometry(_ g: LevelGeometry) {
        GameRenderer.prepareGpu(g)
        guard let gpu = g.gpu as? GpuGeometry else { return }
        geometry = g
        chunks = gpu.chunks
        dyns = gpu.dyns
        coinPos = gpu.coinPos
        if visibleChunk.count < chunks.count {
            visibleChunk = [Bool](repeating: false, count: chunks.count)
            chunkNear = [Bool](repeating: false, count: chunks.count)
        }
    }

    private func ensureBallTexture() {
        let id = ctl.ballId
        if id == ballTexId { return }
        if let s = BallSkins.cached(id) {
            texBall = Gl.upload(s.albedo)
            texBallN = Gl.upload(s.normal)
            ballTexId = id
        } else if pendingBallId != id {
            // never block the main thread on skin generation; keep the old skin until the new one is ready
            pendingBallId = id
            TextureCache.submit { [weak self] in
                _ = BallSkins.skin(id)
                DispatchQueue.main.async { self?.pendingBallId = -1; self?.ctl.view?.requestRender() }
            }
        }
    }

    // ---- frame (Kotlin onDrawFrame) -----------------------------------------------------------------

    /// True once textures, pipelines and static meshes are ready (frames before that are skipped).
    var isReady: Bool { ready }

    func draw(in view: MTKView) {
        if !ready { return }
        let ds = view.drawableSize
        if Int(ds.width) > 0 && Int(ds.height) > 0 && (Int(ds.width) != width || Int(ds.height) != height) {
            #if canImport(UIKit)
            contentScale = Float(view.contentScaleFactor)
            #endif
            onSurfaceChanged(Int(ds.width), Int(ds.height))
        }
        renderFrame(nil) {
            guard let d = view.currentDrawable else { return nil }
            return (d.texture, d)
        }
    }

    /// One frame (Kotlin `onDrawFrame`). `fixedDt` overrides the measured frame time (tests); `target` returns
    /// the texture to resolve into plus the drawable to present (nil = offscreen).
    @discardableResult
    func renderFrame(_ fixedDt: Float?, _ target: () -> (MTLTexture, CAMetalDrawable?)?) -> MTLCommandBuffer? {
        if !ready { return nil }
        inFlight.wait()
        var committed = false
        defer { if !committed { inFlight.signal() } }

        let now = CACurrentMediaTime()
        let dt: Float = fixedDt ?? (lastTime == 0 ? 1 / 60 : Float(now - lastTime).coerceIn(0.0005, 0.1))
        lastTime = now
        ctl.drainQueue(self, dt)
        ensureBallTexture()
        let w = ctl.world
        let active = !ctl.paused
        if active {
            w.update(dt)
            ctl.effects.update(dt)
        }
        let aspect = Float(width) / Float(height)
        if active || ctl.forceCameraUpdate { ctl.camera.update(w, active ? dt : 0, aspect) }
        ctl.forceCameraUpdate = false
        if active && w.level != nil {
            let b = w.ball
            if w.state == .PLAYING || w.state == .FALLING || w.state == .WON { ctl.trail.push(b.pos[0], b.pos[1], b.pos[2]) } else { ctl.trail.reset() }
            // Android spawns one spark every 2nd frame at 60 fps; keep that rate at 120 Hz
            if b.boost > 0 {
                sparkAccum += dt
                if sparkAccum >= 1 / 30 { sparkAccum = 0; ctl.effects.trailSpark(b.pos[0], b.pos[1], b.pos[2]) }
            } else { sparkAccum = 1 / 30 }
        }
        ctl.publishHud()
        autoQuality(dt, active)
        let wantScale: Float
        if off(16384) { wantScale = 0.75 }
        else if off(32768) { wantScale = 0.85 }
        else if ctl.quality == 2 { wantScale = 1 }
        else if ctl.quality == 1 { wantScale = 0.7 }
        else {
            switch autoLevel { case 0: wantScale = 0.85; case 1: wantScale = 0.8; case 2: wantScale = 0.75; default: wantScale = 0.7 }
        }
        if wantScale != appliedScale { appliedScale = wantScale; ctl.requestRenderScale(wantScale) }
        let refl = effectiveReflection()
        if refl != appliedReflection { appliedReflection = refl; createFbo(refl) }
        let shs = effectiveShadow()
        if shs != appliedShadow { appliedShadow = shs; createShadowMap(shs) }

        let pal = Palette.all[(w.level?.palette ?? 0).coerceIn(0, Palette.all.count - 1)]
        let cam = ctl.camera
        let t = w.time
        updateDynamics(t)

        let hasLevel = geometry != nil && w.level != nil
        shadowsThisFrame = false
        frameIndex = (frameIndex + 1) % FRAMES_IN_FLIGHT
        guard let cb = Gl.queue.makeCommandBuffer() else { return nil }
        if hasLevel && shadowTex != nil { renderShadowMap(cb, pal, cam, t) }

        if let fbo = fboTex, let fd = fboDepth, hasLevel {
            let rp = rpRefl
            rp.colorAttachments[0].texture = fbo
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(red: Double(pal.horizon.x), green: Double(pal.horizon.y), blue: Double(pal.horizon.z), alpha: 1)
            rp.colorAttachments[0].storeAction = .store
            rp.depthAttachment.texture = fd
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .dontCare
            if let e = cb.makeRenderCommandEncoder(descriptor: rp) {
                enc = e
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(fboW), height: Double(fboH), znear: 0, zfar: 1))
                e.setFrontFacing(.clockwise)
                e.setCullMode(.back)
                e.setDepthStencilState(dsWrite)
                drawScene(pal, cam, t, true)
                e.endEncoding()
                enc = nil
            }
        }

        guard let tgt = target() else { cb.commit(); return nil }
        let outTex = tgt.0, drawable = tgt.1
        ensureTargets()
        let rp = rpMain
        let clear = MTLClearColor(red: Double(pal.horizon.x), green: Double(pal.horizon.y), blue: Double(pal.horizon.z), alpha: 1)
        if let ms = msaaColor {
            rp.colorAttachments[0].texture = ms
            rp.colorAttachments[0].resolveTexture = outTex
            rp.colorAttachments[0].storeAction = .multisampleResolve
        } else {
            rp.colorAttachments[0].texture = outTex
            rp.colorAttachments[0].resolveTexture = nil
            rp.colorAttachments[0].storeAction = .store
        }
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = clear
        rp.depthAttachment.texture = mainDepth
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 1
        rp.depthAttachment.storeAction = .dontCare
        if let e = cb.makeRenderCommandEncoder(descriptor: rp) {
            enc = e
            e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1))
            e.setFrontFacing(.counterClockwise)
            e.setCullMode(.back)
            e.setDepthStencilState(dsWrite)
            if hasLevel { drawScene(pal, cam, t, false) }
            e.endEncoding()
            enc = nil
        }
        // don't keep the drawable alive between frames
        rp.colorAttachments[0].texture = nil
        rp.colorAttachments[0].resolveTexture = nil
        frameCount += 1
        if let d = drawable { cb.present(d) }
        let sem = inFlight
        cb.addCompletedHandler { _ in sem.signal() }
        cb.commit()
        committed = true
        return cb
    }

    private func autoQuality(_ dt: Float, _ active: Bool) {
        if ctl.quality != 0 || !active || dbg != 0 { return }
        runTime += dt
        if runTime < 5 { return }
        frameAccum += dt; qCount += 1
        if frameAccum > 2.5 {
            let avg = frameAccum / Float(Swift.max(1, qCount))
            if avg > 0.0195 && autoLevel < 3 { autoLevel += 1; fastWindows = 0 }
            // recover after a temporary hiccup (loading, background work) once frames are fast again
            else if avg < 0.0172 && autoLevel > 0 { fastWindows += 1; if fastWindows >= 3 { autoLevel -= 1; fastWindows = 0 } }
            else { fastWindows = 0 }
            frameAccum = 0; qCount = 0
        }
    }

    private func updateDynamics(_ t: Float) {
        let bs = ctl.world.ball.s
        for d in dyns {
            let near = d.obj.s > bs - 40 && d.obj.s < bs + 230
            d.visible = near && d.obj.update(t, &d.model)
        }
    }

    // ---- GL state helpers -------------------------------------------------------------------------------

    @inline(__always) private func v4(_ v: SIMD3<Float>, _ w: Float = 0) -> SIMD4<Float> { SIMD4(v.x, v.y, v.z, w) }

    @inline(__always) private func cull(_ on: Bool) { enc.setCullMode(on ? .back : .none) }

    @inline(__always) private func bindTex(_ t: GTex?, _ unit: Int = 0) {
        guard let t = t ?? texWhite else { return }
        enc.setFragmentTexture(t.tex, index: unit)
        enc.setFragmentSamplerState(t.sampler, index: unit)
    }

    @inline(__always) private func use(_ p: Program) {
        if let ps = inReflection ? p.refl : p.main { enc.setRenderPipelineState(ps) }
    }

    @inline(__always) private func drawLit(_ p: Program, _ mesh: Mesh) {
        withUnsafeBytes(of: &p.u) { raw in
            enc.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1)
            enc.setFragmentBytes(raw.baseAddress!, length: raw.count, index: 1)
        }
        mesh.draw(enc)
    }

    @inline(__always) private func pushUnlit() {
        withUnsafeBytes(of: &unlitU) { raw in
            enc.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1)
            enc.setFragmentBytes(raw.baseAddress!, length: raw.count, index: 1)
        }
    }

    @inline(__always) private func drawUnlit(_ mesh: Mesh) { pushUnlit(); mesh.draw(enc) }

    // ---- shadows ------------------------------------------------------------------------------------------

    private func renderShadowMap(_ cb: MTLCommandBuffer, _ pal: Palette, _ cam: Camera, _ t: Float) {
        guard let st = shadowTex else { return }
        let b = ctl.world.ball
        var fx = cam.target.x - cam.eye.x, fz = cam.target.z - cam.eye.z
        let fl = (fx * fx + fz * fz).squareRoot().coerceAtLeast(1e-3)
        fx /= fl; fz /= fl
        shadowCenter = SIMD3(b.pos[0] + fx * 11, b.pos[1] - 1, b.pos[2] + fz * 11)
        let sd = pal.sunDir
        let upX: Float, upY: Float, upZ: Float
        if abs(sd.y) > 0.98 { upX = 0; upY = 0; upZ = 1 } else { upX = 0; upY = 1; upZ = 0 }
        Matrix.setLookAtM(&lightView, shadowCenter.x + sd.x * 60, shadowCenter.y + sd.y * 60, shadowCenter.z + sd.z * 60,
                          shadowCenter.x, shadowCenter.y, shadowCenter.z, upX, upY, upZ)
        Matrix.orthoM(&lightProj, -shadowRange, shadowRange, -shadowRange, shadowRange, 1, 140)
        lightMat = lightProj * lightView
        // snap to whole texels so shadow edges don't crawl as the camera moves
        let texel = 2 / Float(shadowSize)
        let ox = lightMat.columns.3.x, oy = lightMat.columns.3.y
        lightMat.columns.3.x += (ox / texel + 0.5).rounded(.down) * texel - ox
        lightMat.columns.3.y += (oy / texel + 0.5).rounded(.down) * texel - oy
        shadowMat = biasMat * lightMat

        let rp = rpShadow
        rp.depthAttachment.texture = st
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 1
        rp.depthAttachment.storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc = e
        e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(shadowSize), height: Double(shadowSize), znear: 0, zfar: 1))
        e.setDepthStencilState(dsWrite)
        e.setCullMode(.none)
        e.setDepthBias(3, slopeScale: 1.6, clamp: 0)
        depthU.lightMat = Gl.clipFix * lightMat
        depthU.time = t
        depthU.model = identity
        let reach = shadowRange * 1.5
        var curAlpha = -1
        func pipeFor(_ alpha: Bool) {
            let want = alpha ? 1 : 0
            if want != curAlpha { curAlpha = want; e.setRenderPipelineState(alpha ? pDepthAlpha : pDepth) }
        }
        func drawDepth(_ mesh: Mesh) {
            withUnsafeBytes(of: &depthU) { raw in
                e.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1)
                if curAlpha == 1 { e.setFragmentBytes(raw.baseAddress!, length: raw.count, index: 1) }
            }
            mesh.draw(e)
        }
        for m in GameRenderer.SHADOW_ORDER {
            let p = params[m.rawValue]
            depthU.wind = p.wind
            depthU.alphaTest = p.alphaTest > 0 ? p.alphaTest : -1
            pipeFor(p.alphaTest > 0)
            if p.alphaTest > 0 { bindTex(tex[m.rawValue] ?? texWhite) }
            for c in chunks {
                let dx = c.cx - shadowCenter.x, dz = c.cz - shadowCenter.z
                if (dx * dx + dz * dz).squareRoot() - c.r > reach { continue }
                if let mesh = c.parts[m.rawValue] { drawDepth(mesh) }
            }
        }
        depthU.wind = 0; depthU.alphaTest = -1
        pipeFor(false)
        for dy in dyns {
            if !dy.visible { continue }
            let dx = dy.model.columns.3.x - shadowCenter.x, dz = dy.model.columns.3.z - shadowCenter.z
            if dx * dx + dz * dz > reach * reach { continue }
            depthU.model = dy.model
            drawDepth(dy.mesh)
        }
        var model = identity
        Matrix.translateM(&model, b.pos[0], b.pos[1], b.pos[2])
        depthU.model = model
        drawDepth(ballMesh)
        e.endEncoding()
        enc = nil
        shadowsThisFrame = true
    }

    private func setCommon(_ s: Program, _ pal: Palette, _ cam: Camera, _ vp: simd_float4x4, _ t: Float, _ clip: Bool, _ fogScale: Float = 1) {
        use(s)
        s.u.viewProj = vp
        s.u.time = t
        s.u.sunDir = v4(pal.sunDir)
        s.u.sunColor = v4(pal.sunColor)
        s.u.skyColor = v4(pal.skyAmb)
        s.u.groundColor = v4(pal.groundAmb)
        s.u.fogColor = v4(pal.fog)
        s.u.fogDensity = pal.fogDensity * fogScale
        s.u.camPos = v4(cam.eye)
        s.u.clipY = clip ? 1 : 0
        s.u.uvOffset = SIMD2(0, 0)
        s.u.wind = 0
        s.u.flap = 0
        let sb = bindShadow(!clip)
        s.u.shadowOn = sb.on
        s.u.shadowMat = shadowMat
        s.u.shadowTexel = sb.texel
    }

    /// Kotlin `bindShadow(s, allow)`: binds the shadow map (or an empty depth texture) to unit 2 and returns
    /// the uShadowOn / uShadowTexel values for the caller's uniform block (uShadowMat = `shadowMat`).
    private func bindShadow(_ allow: Bool) -> (on: Float, texel: Float) {
        let on = allow && shadowsThisFrame
        enc.setFragmentTexture(on ? (shadowTex ?? dummyDepth) : dummyDepth, index: 2)
        return (on ? 1 : 0, shadowSize > 0 ? 1 / Float(shadowSize) : 0)
    }

    private func applyMat(_ l: Program, _ m: Mat, _ t: Float) {
        let p = params[m.rawValue]
        l.u.spec = p.spec; l.u.gloss = p.gloss; l.u.bump = p.bump
        l.u.translucent = p.translucent; l.u.wet = p.wet; l.u.emissive = p.emissive
        l.u.wind = p.wind; l.u.alphaTest = p.alphaTest
        l.u.uvOffset = SIMD2(0, m == .BOOSTER ? -t * 1.6 : 0)
        cull(p.cull)
        bindTex(tex[m.rawValue] ?? texWhite)
    }

    private func drawScene(_ pal: Palette, _ cam: Camera, _ t: Float, _ reflection: Bool) {
        inReflection = reflection
        let w = ctl.world
        let vp = Gl.clipFix * (reflection ? cam.reflViewProj : cam.viewProj)
        let ball = w.ball

        // ---- ball
        let def = BallCatalog[ctl.ballId]
        let bs = ballShader
        setCommon(bs, pal, cam, vp, t, reflection)
        bs.u.horizon = v4(pal.horizon); bs.u.zenith = v4(pal.zenith); bs.u.waterColor = v4(pal.water)
        if let mt = def.metalTint, mt.count >= 3 { bs.u.metalTint = SIMD4(mt[0], mt[1], mt[2], 0) } else { bs.u.metalTint = SIMD4(1, 1, 1, 0) }
        bs.u.reflect = def.reflect; bs.u.spec = def.spec; bs.u.gloss = def.gloss; bs.u.emissive = def.emissive
        bs.u.clearcoat = def.clearcoat; bs.u.sheen = def.sheen
        bs.u.time = ctl.clock
        var model = identity
        Matrix.translateM(&model, ball.pos[0], ball.pos[1], ball.pos[2])
        bs.u.model = model * GameRenderer.quatToMatrix(ball.q)
        if let tb = texBall, let tn = texBallN, !off(1024) {
            bindTex(tb, 0)
            bindTex(tn, 1)
            drawLit(bs, ballMesh)
        }

        // ---- static chunks (the reflection pass uses a cheaper shader variant)
        let l = reflection ? litSimple : lit
        setCommon(l, pal, cam, vp, t, reflection)
        l.u.model = identity
        l.u.tint = SIMD4(1, 1, 1, 1)
        let fwdX = cam.target.x - cam.eye.x, fwdY = cam.target.y - cam.eye.y, fwdZ = cam.target.z - cam.eye.z
        let fl = (fwdX * fwdX + fwdY * fwdY + fwdZ * fwdZ).squareRoot()
        let maxDist: Float = reflection ? 120 : 240
        for i in chunks.indices {
            let c = chunks[i]
            let dx = c.cx - cam.eye.x, dy = c.cy - cam.eye.y, dz = c.cz - cam.eye.z
            let dist = (dx * dx + dy * dy + dz * dz).squareRoot()
            let ahead = (dx * fwdX + dy * fwdY + dz * fwdZ) / fl
            visibleChunk[i] = dist - c.r < maxDist && ahead > -c.r - 4
            chunkNear[i] = dist - c.r < 85
        }
        let order = reflection ? GameRenderer.REFL_ORDER : GameRenderer.MAIN_ORDER
        for m in order {
            if off(4) && (m == .FROND || m == .TRUNK) { continue }
            if off(256) { continue }
            applyMat(l, m, t)
            if off(1) { l.u.bump = 0 }
            let detail = m == .METAL || m == .WHITE || m == .GLOW || m == .PAINT || m == .CHECKER
            for i in chunks.indices {
                if !visibleChunk[i] { continue }
                if detail && !chunkNear[i] { continue }
                if let mesh = chunks[i].parts[m.rawValue] { drawLit(l, mesh) }
            }
        }
        cull(true)
        // ---- dynamic objects
        for d in dyns {
            if !d.visible || off(32) { continue }
            if reflection {
                let ddx = d.model.columns.3.x - cam.eye.x, ddz = d.model.columns.3.z - cam.eye.z
                if ddx * ddx + ddz * ddz > 60 * 60 { continue }
            }
            applyMat(l, d.obj.mat, t)
            if let sc = d.obj.uvScroll { l.u.uvOffset = SIMD2(sc(t), 0) }
            l.u.model = d.model
            drawLit(l, d.mesh)
        }
        cull(true)
        l.u.uvOffset = SIMD2(0, 0)

        if !reflection && !off(32) {
            drawCoins(t)
            drawBirds()
        }

        // ---- mountains (both sides visible, light fog)
        setCommon(l, pal, cam, vp, t, reflection, 0.42)
        model = identity
        Matrix.translateM(&model, cam.eye.x, 0, cam.eye.z)
        l.u.model = model
        l.u.spec = 0; l.u.alphaTest = -1; l.u.tint = SIMD4(1, 1, 1, 1); l.u.emissive = 0
        l.u.bump = 0; l.u.wet = 0; l.u.translucent = 0; l.u.shadowOn = 0
        bindTex(tex[Mat.ROCK.rawValue] ?? texWhite)
        cull(false)
        if !off(16) { drawLit(l, mountainMesh) }
        cull(true)

        // ---- water
        if !reflection {
            enc.setRenderPipelineState(pWater)
            waterU.viewProj = vp
            waterU.camPos = v4(cam.eye)
            waterU.time = t
            waterU.sunDir = v4(pal.sunDir); waterU.sunColor = v4(pal.sunColor)
            waterU.horizon = v4(pal.horizon); waterU.zenith = v4(pal.zenith)
            waterU.waterColor = v4(pal.water); waterU.waterDeep = v4(pal.waterDeep)
            waterU.fogColor = v4(pal.fog); waterU.fogDensity = pal.fogDensity
            waterU.useReflection = fboTex != nil ? 1 : 0
            let sb = bindShadow(true)
            waterU.shadowOn = sb.on; waterU.shadowMat = shadowMat; waterU.shadowTexel = sb.texel
            bindTex(texWater, 0)
            enc.setFragmentTexture(fboTex ?? texWhite.tex, index: 1)
            cull(false)
            if !off(8) {
                withUnsafeBytes(of: &waterU) { raw in
                    enc.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1)
                    enc.setFragmentBytes(raw.baseAddress!, length: raw.count, index: 1)
                }
                waterMesh.draw(enc)
            }
            cull(true)
        }

        // ---- sky (drawn last at max depth)
        enc.setRenderPipelineState(reflection ? pSkyRefl : pSkyMain)
        skyU.viewProj = Gl.clipFix * cam.viewProj
        skyU.camPos = v4(cam.eye)
        skyU.horizon = v4(pal.horizon); skyU.zenith = v4(pal.zenith)
        skyU.sunDir = v4(pal.sunDir); skyU.sunColor = v4(pal.sunColor)
        skyU.flip = reflection ? -1 : 1
        skyU.time = ctl.clock
        skyU.cloudAmount = pal.clouds
        skyU.fogColor = v4(pal.fog); skyU.fogDensity = 0
        bindTex(texClouds)
        cull(false)
        enc.setDepthStencilState(dsNoWrite)
        if !off(512) {
            withUnsafeBytes(of: &skyU) { raw in
                enc.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1)
                enc.setFragmentBytes(raw.baseAddress!, length: raw.count, index: 1)
            }
            skyMesh.draw(enc)
        }
        enc.setDepthStencilState(dsWrite)
        cull(true)

        if reflection { return }

        // ---- transparent: foam, contact shadow, ripples, trail, particles
        enc.setDepthStencilState(dsNoWrite)
        enc.setRenderPipelineState(pUnlit)
        unlitU.viewProj = vp
        unlitU.camPos = v4(cam.eye)
        unlitU.fogColor = v4(pal.fog); unlitU.fogDensity = pal.fogDensity
        unlitU.uvOffset = SIMD2(0, 0)
        unlitU.ring = 0
        unlitU.time = t
        // foam rings around posts, rocks and islands
        unlitU.model = identity
        unlitU.tint = SIMD4(1, 1, 1, 0.75)
        unlitU.foam = 1
        bindTex(tex[Mat.FOAM.rawValue] ?? texWhite)
        cull(false)
        if !off(64) {
            for i in chunks.indices where visibleChunk[i] {
                if let mesh = chunks[i].parts[Mat.FOAM.rawValue] { drawUnlit(mesh) }
            }
        }
        cull(true)
        unlitU.foam = 0
        // soft contact shadow right under the ball
        if let lvl = w.level {
            let sy = lvl.surfaceY(ball.s, ball.u, t)
            let ground: Float = sy.isNaN ? 0.02 : sy + 0.025
            let hAbove = (ball.pos[1] - Phys.R - ground).coerceAtLeast(0)
            let a = ((shadowsThisFrame ? 0.32 : 0.55) - hAbove * 0.12).coerceIn(0, 0.55)
            if a > 0.01 && (!sy.isNaN || ball.pos[1] < 3) {
                let size = Phys.R * (shadowsThisFrame ? 2.0 : 2.6) * (1 + hAbove * 0.15)
                model = identity
                Matrix.translateM(&model, ball.pos[0], ground, ball.pos[2])
                Matrix.scaleM(&model, size, 1, size)
                unlitU.model = model
                unlitU.tint = SIMD4(0.05, 0.06, 0.03, a)
                enc.setDepthBias(-2, slopeScale: -2, clamp: 0)
                bindTex(texBlob)
                drawUnlit(quadMesh)
                enc.setDepthBias(0, slopeScale: 0, clamp: 0)
            }
        }
        // ripples
        for r in ctl.effects.ripples {
            if r.z < 0 { continue }
            let k = r.z / 1.8
            model = identity
            Matrix.translateM(&model, r.x, 0.03, r.y)
            let size = 1 + k * 6
            Matrix.scaleM(&model, size, 1, size)
            unlitU.model = model
            unlitU.ring = 0.85
            unlitU.tint = SIMD4(1, 1, 1, (1 - k) * 0.7)
            drawUnlit(quadMesh)
        }
        unlitU.ring = 0
        if w.state == .PLAYING || w.state == .WON || w.state == .FALLING {
            unlitU.model = identity
            unlitU.tint = SIMD4(1, 1, 1, 1)
            bindTex(texWhite)
            cull(false)
            let speedA = ((ball.vs - 3) / 6).coerceIn(0, 1) * 0.42
            pushUnlit()
            ctl.trail.draw(enc, frameIndex, cam, Phys.R, speedA)
            cull(true)
        }
        enc.setRenderPipelineState(pPoints)
        pointU.viewProj = vp
        pointU.viewportH = Float(height)
        if !off(128) {
            withUnsafeBytes(of: &pointU) { raw in enc.setVertexBytes(raw.baseAddress!, length: raw.count, index: 1) }
            ctl.effects.draw(enc, frameIndex)
        }
        enc.setDepthStencilState(dsWrite)
    }

    private func drawCoins(_ t: Float) {
        let w = ctl.world
        guard let lvl = w.level else { return }
        let coins = lvl.coins
        if coins.isEmpty || coinPos.count < coins.count { return }
        let l = lit
        l.u.spec = 1.6; l.u.gloss = 48; l.u.bump = 0; l.u.wet = 0; l.u.translucent = 0
        l.u.emissive = 0.18
        l.u.alphaTest = -1; l.u.wind = 0
        l.u.tint = SIMD4(1, 1, 1, 1)
        bindTex(texWhite)
        let bs = w.ball.s
        let collected = w.collected
        for i in coins.indices {
            if i < collected.count && collected[i] { continue }
            let cs = coins[i].s
            if cs < bs - 6 || cs > bs + 120 { continue }
            var model = identity
            Matrix.translateM(&model, coinPos[i].x, coinPos[i].y + Kt.sin(t * 3 + Float(i)) * 0.06, coinPos[i].z)
            Matrix.rotateM(&model, t * 160 + Float(i) * 25, 0, 1, 0)
            l.u.model = model
            drawLit(l, coinMesh)
        }
        l.u.emissive = 0
    }

    /// A small flock of gulls circling ahead of the camera.
    private func drawBirds() {
        let l = lit
        let cam = ctl.camera
        let t = ctl.clock
        l.u.spec = 0.2; l.u.gloss = 16; l.u.bump = 0; l.u.wet = 0; l.u.translucent = 0
        l.u.emissive = 0.1; l.u.wind = 0; l.u.flap = 0.35; l.u.alphaTest = -1
        l.u.shadowOn = 0
        bindTex(texWhite)
        cull(false)
        var fx = cam.target.x - cam.eye.x, fz = cam.target.z - cam.eye.z
        let fl = (fx * fx + fz * fz).squareRoot().coerceAtLeast(1e-3); fx /= fl; fz /= fl
        let cx = cam.eye.x + fx * 70, cz = cam.eye.z + fz * 70
        let PIf = Float(Double.pi)
        for i in 0..<6 {
            let rad = 14 + Float(i) * 3.5
            let sp = 0.22 + Float(i % 3) * 0.04
            let a = t * sp * (i % 2 == 0 ? 1 : -1) + Float(i) * 1.3
            let x = cx + Kt.cos(a) * rad, z = cz + Kt.sin(a) * rad
            let y = 20 + Float(i % 3) * 4 + Kt.sin(t * 0.5 + Float(i)) * 1.5
            var model = identity
            Matrix.translateM(&model, x, y, z)
            // heading = tangent of the circle
            let hd = Float(Double(i % 2 == 0 ? -a : a + PIf) * (180.0 / Double.pi))
            Matrix.rotateM(&model, hd, 0, 1, 0)
            Matrix.rotateM(&model, i % 2 == 0 ? 18 : -18, 0, 0, 1)
            Matrix.scaleM(&model, 0.9, 0.9, 0.9)
            l.u.model = model
            drawLit(l, birdMesh)
        }
        l.u.flap = 0
        cull(true)
    }

    private static func quatToMatrix(_ q: [Float]) -> simd_float4x4 {
        let x = q[0], y = q[1], z = q[2], w = q[3]
        return simd_float4x4(columns: (
            SIMD4(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0),
            SIMD4(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0),
            SIMD4(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0),
            SIMD4(0, 0, 0, 1)))
    }
}
