import Foundation
import GameKit

/// Android `audio/MusicPlayer`: looping background music with crossfades, plus a quiet lagoon
/// ambience bed. Main thread only. Built on two GameKit music players (music decks + ambience),
/// so `GameKit.MusicPlayer` is spelled out here: this type keeps the Kotlin name.
@MainActor
final class MusicPlayer {
    enum Track: String, CaseIterable {
        case MENU = "music_menu"
        case GAME = "music_game"

        var res: String { rawValue }
    }

    private static let ambienceName = "amb_lagoon"
    /// Android steps each track gain by ±0.06 every 40 ms: a full fade takes 17 steps.
    private static let crossfade: TimeInterval = 0.68

    private let music = GameKit.MusicPlayer()
    private let ambience = GameKit.MusicPlayer()
    private var current: Track?
    private var paused = false
    private var restartObserver: NSObjectProtocol?

    var enabled = true {
        didSet { music.enabled = enabled; ambience.enabled = enabled; apply() }
    }

    var volume: Float = 0.8 {
        didSet { applyVolumes() }
    }

    init() {
        // music: gain * volume * 0.7; ambience: volume * 0.32 (Android applyVolumes)
        var gains: [String: Float] = [:]
        for t in Track.allCases { gains[t.res] = 0.7 }
        music.trackGain = gains
        ambience.trackGain = [Self.ambienceName: 0.32]
        applyVolumes()
        let m = music, a = ambience, amb = Self.ambienceName
        let names = Track.allCases.map(\.res)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for n in names { m.load(n) }
            a.load(amb)
            Task { @MainActor in self?.apply() }
        }
        restartObserver = NotificationCenter.default.addObserver(forName: .gameAudioRestarted, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
    }

    func play(_ t: Track) {
        if current == t { apply(); return }
        current = t
        apply()
    }

    /// Always tells GameKit the wanted track (it stays silent while disabled), so re-enabling starts the right one.
    private func apply() {
        if paused { return }
        guard let cur = current else { return }
        music.play(cur.res, fade: Self.crossfade)
        ambience.play(Self.ambienceName, fade: 0.04)
    }

    private func applyVolumes() {
        music.volume = volume
        ambience.volume = volume
    }

    /// The engine itself is paused with the app (`SoundManager.suspend`), which keeps the music position.
    func onPause() { paused = true }

    func onResume() { paused = false; apply() }

    func release() {
        music.stop(fade: 0)
        ambience.stop(fade: 0)
    }
}
