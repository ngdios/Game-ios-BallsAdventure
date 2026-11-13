import Foundation

// Port of Kotlin `engine/TextureCache.kt`.

/// Minimal blocking future (Kotlin `java.util.concurrent.Future<TexData>`).
final class TexFuture {
    private let cond = NSCondition()
    private var value: TexData?

    func set(_ v: TexData) { cond.lock(); value = v; cond.broadcast(); cond.unlock() }

    var isDone: Bool { cond.lock(); defer { cond.unlock() }; return value != nil }

    func get() -> TexData {
        cond.lock()
        while value == nil { cond.wait() }
        let v = value!
        cond.unlock()
        return v
    }
}

/// CPU texture data generated once per process, in parallel, while the splash plays.
/// Results are cached on disk as `tex_<name>_v3.bin` in Caches (same layout as Android's DataOutputStream:
/// big-endian w, h, repeat, mipmap, then ARGB ints).
enum TextureCache {
    private static let pool: OperationQueue = {
        let q = OperationQueue()
        q.name = "tex-gen"
        q.maxConcurrentOperationCount = ProcessInfo.processInfo.activeProcessorCount.coerceIn(2, 6)
        q.qualityOfService = .userInitiated
        return q
    }()

    /// Where textures are cached (Android sets `cacheDir`). Defaults to the app's Caches directory.
    static var dir: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    private static let VERSION = 3

    private static func job(_ name: String, _ f: @escaping () -> TexData) -> TexFuture {
        let fut = TexFuture()
        pool.addOperation {
            if let t = loadFile(name) { fut.set(t); return }
            let t = f()
            saveFile(name, t)
            fut.set(t)
        }
        return fut
    }

    private static func file(_ name: String) -> URL? { dir?.appendingPathComponent("tex_\(name)_v\(VERSION).bin") }

    static func loadFile(_ name: String) -> TexData? {
        guard let f = file(name), let data = try? Data(contentsOf: f, options: .mappedIfSafe) else { return nil }
        let ok: TexData? = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> TexData? in
            guard raw.count >= 10 else { return nil }
            func i32(_ o: Int) -> Int { Int(Int32(bitPattern: UInt32(raw[o]) << 24 | UInt32(raw[o + 1]) << 16 | UInt32(raw[o + 2]) << 8 | UInt32(raw[o + 3]))) }
            let w = i32(0), h = i32(4)
            let rep = raw[8] != 0, mip = raw[9] != 0
            guard w > 0, h > 0, w <= 8192, h <= 8192, raw.count >= 10 + w * h * 4 else { return nil }
            var px = [UInt32](repeating: 0, count: w * h)
            px.withUnsafeMutableBufferPointer { dst in
                var o = 10
                for i in 0..<(w * h) {
                    dst[i] = UInt32(raw[o]) << 24 | UInt32(raw[o + 1]) << 16 | UInt32(raw[o + 2]) << 8 | UInt32(raw[o + 3])
                    o += 4
                }
            }
            return TexData(w, h, px, repeat: rep, mipmap: mip)
        }
        if ok == nil { try? FileManager.default.removeItem(at: f) }
        return ok
    }

    static func saveFile(_ name: String, _ t: TexData) {
        guard let f = file(name) else { return }
        var bytes = [UInt8](repeating: 0, count: 10 + t.px.count * 4)
        func put(_ v: UInt32, _ o: Int) {
            bytes[o] = UInt8(truncatingIfNeeded: v >> 24); bytes[o + 1] = UInt8(truncatingIfNeeded: v >> 16)
            bytes[o + 2] = UInt8(truncatingIfNeeded: v >> 8); bytes[o + 3] = UInt8(truncatingIfNeeded: v)
        }
        put(UInt32(t.w), 0); put(UInt32(t.h), 4)
        bytes[8] = t.repeat ? 1 : 0; bytes[9] = t.mipmap ? 1 : 0
        bytes.withUnsafeMutableBufferPointer { b in
            var o = 10
            for c in t.px {
                b[o] = UInt8(truncatingIfNeeded: c >> 24); b[o + 1] = UInt8(truncatingIfNeeded: c >> 16)
                b[o + 2] = UInt8(truncatingIfNeeded: c >> 8); b[o + 3] = UInt8(truncatingIfNeeded: c)
                o += 4
            }
        }
        let tmp = f.deletingLastPathComponent().appendingPathComponent(f.lastPathComponent + ".tmp")
        do {
            try Data(bytes).write(to: tmp)
            if Darwin.rename(tmp.path, f.path) != 0 { try? FileManager.default.removeItem(at: tmp) }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    private static let started = DispatchTime.now()
    private static let fPlanks = job("planks") { TextureGen.planks() }
    private static let fClouds = job("clouds") { TextureGen.clouds() }
    private static let fDarkWood = job("darkWood") { TextureGen.darkWood() }
    private static let fRock = job("rock") { TextureGen.rock() }
    private static let fWater = job("waterNormals") { TextureGen.waterNormals() }
    private static let fFrond = job("frond") { TextureGen.frond() }
    private static let fTrunk = job("trunk") { TextureGen.trunk() }
    private static let fSand = job("sand") { TextureGen.sand() }
    private static let fMetal = job("metal") { TextureGen.metal() }
    private static let fChecker = job("checker") { TextureGen.checker() }
    private static let fBooster = job("booster") { TextureGen.booster() }
    private static let fBounce = job("bouncePad") { TextureGen.bouncePad() }
    private static let fBlob = job("blob") { TextureGen.blob() }
    private static let fFoam = job("foam") { TextureGen.foam() }
    private static let fPaint = job("paint") { TextureGen.paint() }

    static var planks: TexData { fPlanks.get() }
    static var darkWood: TexData { fDarkWood.get() }
    static var rock: TexData { fRock.get() }
    static var trunk: TexData { fTrunk.get() }
    static var frond: TexData { fFrond.get() }
    static var sand: TexData { fSand.get() }
    static var water: TexData { fWater.get() }
    static var clouds: TexData { fClouds.get() }
    static var metal: TexData { fMetal.get() }
    static var checker: TexData { fChecker.get() }
    static var booster: TexData { fBooster.get() }
    static var bounce: TexData { fBounce.get() }
    static var blob: TexData { fBlob.get() }
    static var foam: TexData { fFoam.get() }
    static var paint: TexData { fPaint.get() }
    static let white = TextureGen.white()

    private static let readyLock = NSLock()
    private static var _ready = false
    /// True once every world texture (and the Metal shader library) is ready.
    static var ready: Bool { readyLock.lock(); defer { readyLock.unlock() }; return _ready }

    /// Starts generation (or disk loading) of every texture, plus the runtime Metal shader compile, without blocking.
    static func start() {
        _ = all()
        Gl.prepareAsync()
    }

    private static func all() -> [TexFuture] {
        [fPlanks, fClouds, fDarkWood, fRock, fWater, fFrond, fTrunk, fSand, fMetal, fChecker, fBooster, fBounce, fBlob, fFoam, fPaint]
    }

    /// Blocks until every texture is generated (and the shader library is compiled). Safe to call from any
    /// thread except the main thread during normal play (it can take a second on first launch).
    static func warmUp() {
        if ready { return }
        start()
        for f in all() { _ = f.get() }
        Gl.waitUntilPrepared()
        readyLock.lock(); _ready = true; readyLock.unlock()
        _ = started
    }

    /// `await TextureCache.warmUpAsync()` — runs `warmUp()` off the main thread.
    static func warmUpAsync() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { warmUp(); c.resume() }
        }
    }

    /// Runs background work on the texture pool (ball skins, thumbnails).
    static func submit(_ r: @escaping () -> Void) { pool.addOperation(r) }
}
