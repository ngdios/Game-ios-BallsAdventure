import SwiftUI
import UIKit
import MetalKit
import GameKit

// Port of Kotlin `engine/GameSurfaceView.kt` (GLSurfaceView) → MTKView + a SwiftUI wrapper.

/// The MTKView that hosts the renderer. 120 Hz, draws on the main thread, paused when hidden
/// (Android RENDERMODE_WHEN_DIRTY: it then only draws on `requestRender()`), paused in the background.
/// The drawable is rendered at `renderScale` × native pixels and upscaled by Core Animation, exactly like
/// Android's `SurfaceHolder.setFixedSize`.
final class GameMTKView: MTKView {
    let controller: GameController
    private let renderer: GameRenderer
    private var appliedScale: Float = 0
    private var baseW = 0
    private var baseH = 0
    private var active = true
    private var backgrounded = false
    private var observers: [NSObjectProtocol] = []

    init(controller: GameController, msaa: Bool) {
        self.controller = controller
        renderer = GameRenderer(controller, msaa: msaa)
        super.init(frame: .zero, device: Gl.device)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .invalid   // the renderer owns its (memoryless) MSAA colour + depth targets
        sampleCount = 1
        framebufferOnly = true
        autoResizeDrawable = false
        preferredFramesPerSecond = 120
        isOpaque = true
        backgroundColor = UIColor(red: 0.07, green: 0.25, blue: 0.24, alpha: 1)
        isUserInteractionEnabled = false
        isMultipleTouchEnabled = false
        clearColor = MTLClearColor(red: 0.07, green: 0.25, blue: 0.24, alpha: 1)
        delegate = renderer
        enableSetNeedsDisplay = false
        isPaused = false
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.backgrounded = true; self?.applyPaused()
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.backgrounded = false; self?.applyPaused(); self?.requestRender()
        })
        controller.view = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let s = window?.screen.scale { contentScaleFactor = s }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sc = contentScaleFactor
        let w = Int((bounds.width * sc).rounded()), h = Int((bounds.height * sc).rounded())
        if w <= 0 || h <= 0 || (w == baseW && h == baseH) { return }
        baseW = w; baseH = h
        let s = appliedScale
        appliedScale = 0
        if s > 0 { setRenderScale(s) } else { drawableSize = CGSize(width: w, height: h) }
    }

    /// Renders the 3D view at a fraction of the screen resolution; the display hardware upscales it.
    func setRenderScale(_ scale: Float) {
        let s = scale.coerceIn(0.5, 1)
        if s == appliedScale || baseW == 0 { appliedScale = s; return }
        appliedScale = s
        if s >= 0.999 {
            drawableSize = CGSize(width: baseW, height: baseH)
        } else {
            drawableSize = CGSize(width: Swift.max(2, Int(Float(baseW) * s) & ~1), height: Swift.max(2, Int(Float(baseH) * s) & ~1))
        }
    }

    /// Kotlin `setActive`: continuous rendering while the world is on screen, on-demand otherwise.
    func setActive(_ active: Bool) {
        if self.active == active { return }
        self.active = active
        applyPaused()
        if !active { requestRender() }
    }

    private func applyPaused() {
        let run = active && !backgrounded
        enableSetNeedsDisplay = !run
        isPaused = !run
    }

    /// Kotlin `GLSurfaceView.requestRender()`: draws a frame soon when rendering on demand. Any thread.
    func requestRender() {
        if !Thread.isMainThread { DispatchQueue.main.async { [weak self] in self?.requestRender() }; return }
        if backgrounded { return }
        if isPaused { setNeedsDisplay() }
    }
}

/// SwiftUI host for the 3D world (Kotlin `AndroidView(factory = { glView })` + `glView.setActive(...)`).
/// One instance lives behind every screen; `active` pauses it while an opaque screen covers it.
struct GameSurfaceView: UIViewRepresentable {
    let controller: GameController
    var active: Bool
    var msaa: Bool

    init(controller: GameController, active: Bool = true, msaa: Bool = true) {
        self.controller = controller
        self.active = active
        self.msaa = msaa
    }

    func makeUIView(context: Context) -> GameMTKView {
        let v = controller.surface(msaa: msaa)
        v.setActive(active)
        return v
    }

    func updateUIView(_ uiView: GameMTKView, context: Context) { uiView.setActive(active) }
}
