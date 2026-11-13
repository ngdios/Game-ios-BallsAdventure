import Foundation
import Observation
import GameKit

// Port of Kotlin `engine/GameController.kt`: the bridge between the SwiftUI screens and the render loop.
// World mutations are queued and executed at the start of a frame (the MTKView draws on the main thread).

struct Hud: Equatable {
    var level: Int = 0
    var progress: Float = 0
    var coins: Int = 0
    var totalCoins: Int = 0
    var state: WorldState = .ATTRACT
    var loading: Bool = true
}

/// Kotlin `sealed interface GameEvent` (case names kept: `.Won(...)`, `.Failed(...)`, …).
enum GameEvent {
    case Won(level: Int, stars: Int, coins: Int, totalCoins: Int)
    case Failed(level: Int)
    case Started
    case Respawned
    case Checkpoint
}

@Observable
final class GameController: WorldListener {
    @ObservationIgnored private let sound: SoundManager
    @ObservationIgnored private let haptics: Haptics
    @ObservationIgnored private(set) lazy var world: GameWorld = {
        let w = GameWorld(self)
        w.effects = self.effects
        return w
    }()
    @ObservationIgnored let camera = Camera()
    @ObservationIgnored let effects = Effects()
    @ObservationIgnored let trail = Trail()

    @ObservationIgnored var ballId = 0
    /// 0 = Auto, 1 = Low, 2 = High.
    @ObservationIgnored var quality = 0
    @ObservationIgnored private(set) var paused = false
    @ObservationIgnored var forceCameraUpdate = false
    /// Seconds of render time (sky clouds, ball pulse, birds). Android adds 1/60 per frame at 60 fps.
    @ObservationIgnored private(set) var clock: Float = 0

    @ObservationIgnored private var queue: [(GameRenderer) -> Void] = []
    @ObservationIgnored private let qLock = NSLock()
    @ObservationIgnored private let bg = DispatchQueue(label: "level-builder", qos: .userInitiated)
    @ObservationIgnored private var loadedLevel = -1
    @ObservationIgnored private var loadingLevel = -1
    @ObservationIgnored private var loadToken = 0

    /// Kotlin `hud: StateFlow<Hud>` — observable; only reassigned when it actually changes.
    private(set) var hud = Hud()

    /// Kotlin `events: SharedFlow<GameEvent>`: every `for await e in controller.events` gets its own stream
    /// (buffer 16, like `extraBufferCapacity = 16`); events with no listener are dropped.
    var events: AsyncStream<GameEvent> {
        AsyncStream(bufferingPolicy: .bufferingNewest(16)) { cont in
            let id = UUID()
            subLock.lock(); subscribers[id] = cont; subLock.unlock()
            cont.onTermination = { [weak self] _ in
                guard let self else { return }
                self.subLock.lock(); self.subscribers[id] = nil; self.subLock.unlock()
            }
        }
    }
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<GameEvent>.Continuation] = [:]
    @ObservationIgnored private let subLock = NSLock()

    private func emit(_ e: GameEvent) {
        subLock.lock(); let subs = Array(subscribers.values); subLock.unlock()
        for s in subs { s.yield(e) }
    }

    /// The 3D view (Kotlin `view: GLSurfaceView?`).
    @ObservationIgnored weak var view: GameMTKView? {
        didSet { view?.requestRender() }
    }
    @ObservationIgnored private var surfaceView: GameMTKView?

    init(sound: SoundManager, haptics: Haptics) {
        self.sound = sound
        self.haptics = haptics
        _ = world
    }

    /// The single MTKView behind every screen (created on first use, then reused).
    func surface(msaa: Bool = true) -> GameMTKView {
        if let v = surfaceView { return v }
        let v = GameMTKView(controller: self, msaa: msaa)
        surfaceView = v
        return v
    }

    /// Asks the view to change the 3D render resolution (called from the render loop).
    func requestRenderScale(_ scale: Float) {
        DispatchQueue.main.async { [weak self] in self?.view?.setRenderScale(scale) }
    }

    private func post(_ op: @escaping (GameRenderer) -> Void) {
        qLock.lock(); queue.append(op); qLock.unlock()
        view?.requestRender()
    }

    func drainQueue(_ r: GameRenderer, _ dt: Float) {
        clock += dt
        while true {
            qLock.lock()
            if queue.isEmpty { qLock.unlock(); break }
            let op = queue.removeFirst()
            qLock.unlock()
            op(r)
        }
    }

    private func setHud(_ h: Hud) { if h != hud { hud = h } }

    /// Ensures [n] is generated and installed, then runs [then] in the render loop.
    private func withLevel(_ n: Int, _ then: @escaping (GameRenderer) -> Void) {
        let level = n.coerceIn(1, LevelGenerator.MAX_LEVEL)
        loadToken += 1
        let token = loadToken
        if loadedLevel == level { loadingLevel = -1; post(then); return }
        loadingLevel = level
        var h = hud; h.loading = true; h.level = level; setHud(h)
        bg.async { [weak self] in
            let l = LevelGenerator.generate(level)
            let g = LevelMesh(l).build()
            GameRenderer.prepareGpu(g)
            self?.post { [weak self] r in
                guard let self else { return }
                if token != self.loadToken { if self.loadingLevel == level { self.loadingLevel = -1 }; return }
                r.installGeometry(g)
                self.world.setLevel(l)
                self.camera.snap()
                self.effects.clear(); self.trail.reset()
                self.loadedLevel = level
                self.loadingLevel = -1
                then(r)
            }
        }
    }

    func showHome(_ level: Int) {
        paused = false
        withLevel(level) { [weak self] _ in
            guard let self else { return }
            self.world.showAttract(); self.camera.snap(); self.effects.clear(); self.trail.reset()
        }
    }

    func showStore() {
        paused = false
        post { [weak self] _ in self?.world.showStore() }
    }

    func leaveStore() { post { [weak self] _ in if self?.world.state == .STORE { self?.world.showAttract() } } }

    @ObservationIgnored private var requestedBall = -1

    func selectBall(_ id: Int) {
        requestedBall = id
        if id == ballId { return }
        if BallSkins.cached(id) != nil { ballId = id; view?.requestRender(); return }
        TextureCache.submit { [weak self] in
            _ = BallSkins.skin(id)
            // ignore results that arrive after the player moved on to another ball
            DispatchQueue.main.async {
                guard let self, self.requestedBall == id else { return }
                self.ballId = id; self.view?.requestRender()
            }
        }
    }

    func startLevel(_ level: Int) {
        paused = false
        sound.resume()
        withLevel(level) { [weak self] _ in
            guard let self else { return }
            self.world.prepare(); self.effects.clear(); self.trail.reset(); self.camera.snap()
        }
    }

    func retry() {
        paused = false
        post { [weak self] _ in
            guard let self else { return }
            self.world.retry(); self.effects.clear(); self.trail.reset(); self.camera.snap()
        }
    }

    func pause() {
        if paused { return }
        paused = true
        forceCameraUpdate = true
        sound.setRolling(0, false)
    }

    func resume() { paused = false; view?.requestRender() }

    func abandon() { post { [weak self] _ in self?.world.showAttract() } }

    // ---- HUD -----------------------------------------------------------------------------------

    @ObservationIgnored private var lastProgress: Float = -1

    func publishHud() {
        guard let l = world.level else { return }
        let p = world.progress
        let h = hud
        if abs(p - lastProgress) > 0.003 || h.state != world.state || h.coins != world.coinsCollected || h.loading || h.level != l.number {
            lastProgress = p
            setHud(Hud(level: l.number, progress: p, coins: world.coinsCollected, totalCoins: world.totalCoins, state: world.state, loading: loadingLevel != -1))
        }
    }

    // ---- WorldListener (render loop) -----------------------------------------------------------

    func onStart() { emit(.Started) }
    func onCoin(_ collected: Int, _ total: Int) { sound.coin(); haptics.tick() }
    func onJump() { sound.play(.JUMP, 0.8) }
    func onLand(_ strength: Float) { sound.play(.LAND, 0.4 + strength * 0.6); haptics.land(strength); camera.addShake(strength * 0.6) }
    func onBoost() { sound.play(.BOOST, 0.9, minGapMs: 300); haptics.click() }
    func onHit(_ strength: Float) { sound.play(.HIT, strength); haptics.heavy(); camera.addShake(0.5 * strength) }
    func onSwing() { sound.play(.SWING, 0.45, minGapMs: 250) }
    func onSplash() { sound.play(.SPLASH, 1); haptics.heavy() }
    func onCheckpoint() { sound.play(.STAR, 0.8); haptics.click(); emit(.Checkpoint) }
    func onWin(_ stars: Int, _ coins: Int) {
        sound.play(.WIN, 1); haptics.success()
        guard let l = world.level else { return }
        emit(.Won(level: l.number, stars: stars, coins: coins, totalCoins: l.coins.count))
    }
    func onFail() {
        sound.play(.FAIL, 0.9); haptics.fail()
        guard let l = world.level else { return }
        emit(.Failed(level: l.number))
    }
    func onRespawn() { sound.play(.WHOOSH, 0.8); emit(.Respawned) }
    func onRolling(_ speed: Float, _ grounded: Bool) { sound.setRolling(paused ? 0 : speed, grounded) }
}
