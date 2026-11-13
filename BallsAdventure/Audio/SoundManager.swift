import Foundation
import GameKit

/// Android `audio/Sfx` (res/raw names; files are `Resources/Audio/<res>.caf`).
enum Sfx: Int, CaseIterable {
    case CLICK, WHOOSH, COIN, STAR, JUMP, LAND, BOOST, HIT, SWING, SPLASH, WIN, FAIL, UNLOCK, ROLL

    var res: String {
        switch self {
        case .CLICK: return "sfx_click"
        case .WHOOSH: return "sfx_whoosh"
        case .COIN: return "sfx_coin"
        case .STAR: return "sfx_star"
        case .JUMP: return "sfx_jump"
        case .LAND: return "sfx_land"
        case .BOOST: return "sfx_boost"
        case .HIT: return "sfx_hit"
        case .SWING: return "sfx_swing"
        case .SPLASH: return "sfx_splash"
        case .WIN: return "sfx_win"
        case .FAIL: return "sfx_fail"
        case .UNLOCK: return "sfx_unlock"
        case .ROLL: return "sfx_roll"
        }
    }
}

/// Android `SoundManager`: low-latency effects (SoundPool, 12 streams) on GameKit `SoundBank`,
/// including the speed-following rolling loop. Safe to call from any thread.
final class SoundManager: @unchecked Sendable {
    private let bank = SoundBank(voices: 12)
    private let lock = NSLock()
    private var loaded = [Bool](repeating: false, count: Sfx.allCases.count)
    private var lastPlayed = [Int64](repeating: Int64.min / 2, count: Sfx.allCases.count)
    private var _enabled = true
    private var _volume: Float = 1
    private var rollVoice: Int?
    private var rollVol: Float = 0
    private var lastCoin: Int64 = Int64.min / 2
    private var coinStreak = 0
    private var suspended = false
    private var restartObserver: NSObjectProtocol?

    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set {
            lock.lock(); _enabled = newValue; lock.unlock()
            if !newValue { setRollVolume(0) }
        }
    }

    /// Master effects volume 0...1 (multiplied into every play, like Android).
    var volume: Float {
        get { lock.lock(); defer { lock.unlock() }; return _volume }
        set { lock.lock(); _volume = newValue; lock.unlock() }
    }

    init() {
        // SoundPool.load is asynchronous on Android; decode off the main thread here too.
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            for s in Sfx.allCases {
                let ok = bank.load(s.res)
                lock.lock(); loaded[s.rawValue] = ok; lock.unlock()
                if s == .ROLL && ok {
                    AudioSystem.shared.start() // idempotent; makes sure the .ambient session is set first
                    startRoll()
                }
            }
        }
        // After an interruption or route change the engine restarts and looping voices are gone.
        restartObserver = NotificationCenter.default.addObserver(forName: .gameAudioRestarted, object: nil, queue: nil) { [weak self] _ in
            self?.restartRoll()
        }
    }

    private static func uptimeMs() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }

    private func startRoll() {
        lock.lock()
        let need = rollVoice == nil
        lock.unlock()
        guard need else { return }
        let v = bank.play(Sfx.ROLL.res, volume: 0, rate: 1, loop: true)
        lock.lock(); rollVoice = v; lock.unlock()
    }

    private func restartRoll() {
        lock.lock()
        let old = rollVoice
        rollVoice = nil
        rollVol = 0
        let ok = loaded[Sfx.ROLL.rawValue]
        lock.unlock()
        if let old { bank.stop(voice: old) }
        if ok { startRoll() }
    }

    /// `play(s, vol, rate, minGapMs)`.
    func play(_ s: Sfx, _ vol: Float = 1, _ rate: Float = 1, minGapMs: Int = 40) {
        lock.lock()
        guard _enabled && !suspended && loaded[s.rawValue] else { lock.unlock(); return }
        let now = Self.uptimeMs()
        if now - lastPlayed[s.rawValue] < Int64(minGapMs) { lock.unlock(); return }
        lastPlayed[s.rawValue] = now
        let v = min(max(vol * _volume, 0), 1)
        lock.unlock()
        bank.play(s.res, volume: v, rate: min(max(rate, 0.5), 2))
    }

    /// Labelled form of `play` (`sound.play(.JUMP, vol: 0.8)`).
    func play(_ s: Sfx, vol: Float, rate: Float = 1, minGapMs: Int = 40) {
        play(s, vol, rate, minGapMs: minGapMs)
    }

    func coin() {
        lock.lock()
        let now = Self.uptimeMs()
        coinStreak = now - lastCoin < 700 ? min(coinStreak + 1, 8) : 0
        lastCoin = now
        let streak = coinStreak
        lock.unlock()
        play(.COIN, 0.8, 1 + Float(streak) * 0.045, minGapMs: 20)
    }

    func click() { play(.CLICK, 0.7) }

    /// Called ~20x per second with the ball speed in m/s.
    func setRolling(_ speed: Float, _ grounded: Bool) {
        lock.lock()
        guard let voice = rollVoice else { lock.unlock(); return }
        let target: Float = (!_enabled || suspended || !grounded) ? 0 : min(max(speed / 9, 0), 1) * 0.6 * _volume
        rollVol += (target - rollVol) * 0.35
        let v = rollVol
        lock.unlock()
        bank.update(voice: voice, volume: v, rate: min(max(0.65 + speed / 9 * 0.75, 0.5), 1.9))
    }

    func setRolling(speed: Float, grounded: Bool) { setRolling(speed, grounded) }

    private func setRollVolume(_ v: Float) {
        lock.lock()
        let voice = rollVoice
        lock.unlock()
        if let voice { bank.update(voice: voice, volume: v) }
    }

    /// App went to the background: silence the roll loop and pause all audio (SoundPool.autoPause).
    func suspend() {
        lock.lock(); suspended = true; rollVol = 0; lock.unlock()
        setRollVolume(0)
        AudioSystem.shared.suspend()
    }

    func resume() {
        lock.lock()
        suspended = false
        let needRoll = rollVoice == nil && loaded[Sfx.ROLL.rawValue]
        lock.unlock()
        AudioSystem.shared.resume()
        if needRoll { startRoll() }
    }
}
