import Foundation
import GameKit

/// Android `haptics/Haptics` (VibrationEffect one-shots, predefined clicks and waveforms) on
/// GameKit `Haptics` / `HapticEngine`. Keeps the Kotlin name, so GameKit's type is spelled
/// `GameKit.Haptics` in this app. Safe to call from any thread (work hops to the main actor).
final class Haptics: @unchecked Sendable {
    private let lock = NSLock()
    private var _enabled = true

    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set {
            lock.lock(); _enabled = newValue; lock.unlock()
            onMain { GameKit.Haptics.enabled = newValue }
        }
    }

    init() {
        onMain { GameKit.Haptics.prepare() }
    }

    /// EFFECT_TICK (fallback 8 ms @ 60).
    func tick() {
        guard enabled else { return }
        onMain { GameKit.Haptics.tick() }
    }

    /// EFFECT_CLICK (fallback 14 ms @ 120).
    func click() {
        guard enabled else { return }
        onMain { GameKit.Haptics.rigidTap(0.75) }
    }

    /// EFFECT_HEAVY_CLICK (fallback 30 ms @ 220).
    func heavy() {
        guard enabled else { return }
        onMain { GameKit.Haptics.heavy() }
    }

    /// oneShot(12 + 25·strength ms, 70 + 150·strength): a landing thump that scales with the impact.
    func land(_ strength: Float) {
        guard enabled else { return }
        let s = min(max(strength, 0), 1)
        let amp = Float(min(max(Int(70 + 150 * strength), 1), 255))
        onMain { HapticEngine.shared.playTransient(intensity: amp / 255, sharpness: 0.5 - 0.3 * s) }
    }

    func land(strength: Float) { land(strength) }

    /// Waveform 0/30/70/30/70/60 ms at 0/120/0/160/0/230.
    func success() {
        guard enabled else { return }
        onMain { GameKit.Haptics.pattern(timings: [0, 30, 70, 30, 70, 60], amplitudes: [0, 120, 0, 160, 0, 230]) }
    }

    /// Waveform 0/120/60/200 ms at 0/200/0/120.
    func fail() {
        guard enabled else { return }
        onMain { GameKit.Haptics.pattern(timings: [0, 120, 60, 200], amplitudes: [0, 200, 0, 120]) }
    }
}

/// Runs `body` on the main actor: inline when already on the main thread, else queued.
func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated { body() }
    } else {
        Task { @MainActor in body() }
    }
}
