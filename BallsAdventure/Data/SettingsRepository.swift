import Foundation
import Observation
import GameKit

// Port of Kotlin `data/SettingsRepository.kt`. SharedPreferences "settings" → GameKit `Prefs(name: "settings")`
// with the same keys and value types.

struct Settings: Equatable {
    var musicOn: Bool = true
    var musicVolume: Float = 0.8
    var sfxOn: Bool = true
    var sfxVolume: Float = 1
    var hapticsOn: Bool = true
    var sensitivity: Float = 1
    /// 0 = auto, 1 = low, 2 = high
    var quality: Int = 0
    var onboardingDone: Bool = false
    /// Levels screen shows the winding map (true) or the grid (false).
    var levelsMap: Bool = true

    /// Kotlin data-class `copy(...)`.
    func copy(musicOn: Bool? = nil, musicVolume: Float? = nil, sfxOn: Bool? = nil, sfxVolume: Float? = nil,
              hapticsOn: Bool? = nil, sensitivity: Float? = nil, quality: Int? = nil, onboardingDone: Bool? = nil,
              levelsMap: Bool? = nil) -> Settings {
        var s = self
        if let v = musicOn { s.musicOn = v }
        if let v = musicVolume { s.musicVolume = v }
        if let v = sfxOn { s.sfxOn = v }
        if let v = sfxVolume { s.sfxVolume = v }
        if let v = hapticsOn { s.hapticsOn = v }
        if let v = sensitivity { s.sensitivity = v }
        if let v = quality { s.quality = v }
        if let v = onboardingDone { s.onboardingDone = v }
        if let v = levelsMap { s.levelsMap = v }
        return s
    }
}

@Observable
final class SettingsRepository {
    private let prefs: Prefs
    /// Kotlin `state: StateFlow<Settings>` (read `state` directly; SwiftUI observes it).
    private(set) var state: Settings

    init(prefs: Prefs = Prefs(name: "settings")) {
        self.prefs = prefs
        self.state = SettingsRepository.load(prefs)
    }

    private static func load(_ prefs: Prefs) -> Settings {
        Settings(
            musicOn: prefs.bool("musicOn", true),
            musicVolume: prefs.float("musicVolume", 0.8),
            sfxOn: prefs.bool("sfxOn", true),
            sfxVolume: prefs.float("sfxVolume", 1),
            hapticsOn: prefs.bool("hapticsOn", true),
            sensitivity: prefs.float("sensitivity", 1),
            quality: prefs.int("quality", 0),
            onboardingDone: prefs.bool("onboardingDone", false),
            levelsMap: prefs.bool("levelsMap", true)
        )
    }

    func update(_ f: (Settings) -> Settings) {
        let s = f(state)
        state = s
        prefs.set("musicOn", s.musicOn)
        prefs.set("musicVolume", s.musicVolume)
        prefs.set("sfxOn", s.sfxOn)
        prefs.set("sfxVolume", s.sfxVolume)
        prefs.set("hapticsOn", s.hapticsOn)
        prefs.set("sensitivity", s.sensitivity)
        prefs.set("quality", s.quality)
        prefs.set("onboardingDone", s.onboardingDone)
        prefs.set("levelsMap", s.levelsMap)
    }

    /// Swift convenience: `settings.edit { $0.musicOn.toggle() }` (same as `update`).
    func edit(_ f: (inout Settings) -> Void) {
        update { s in var c = s; f(&c); return c }
    }
}
