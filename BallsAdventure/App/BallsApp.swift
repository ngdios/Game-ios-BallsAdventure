import SwiftUI
import Observation
import GameKit

/// Android `AppGraph` (BallsApp.kt): simple manual dependency container, injected into the view tree
/// with `.environment(graph)` and read with `@Environment(AppGraph.self)` (Compose `LocalGraph`).
@MainActor
@Observable
final class AppGraph {
    /// The one container (Android keeps it on the Application object).
    static let shared = AppGraph()

    let settings: SettingsRepository
    let progress: ProgressRepository
    let sound: SoundManager
    let music: MusicPlayer
    let haptics: Haptics
    /// Rewarded-ad seam. Grants instantly until a real ad network is plugged into `Ads.rewarded`.
    var ads: RewardedAdGateway { Ads.rewarded }
    let controller: GameController
    /// Bumped when the app goes to the background so an active game can show its pause menu.
    var pauseSignal = 0

    private init() {
        settings = SettingsRepository()
        progress = ProgressRepository()
        sound = SoundManager()
        music = MusicPlayer()
        // after the voices are attached: sets the .ambient session and starts the engine
        AudioSystem.shared.start()
        haptics = Haptics()
        controller = GameController(sound: sound, haptics: haptics)
        applySettings(settings.state)
        controller.ballId = progress.state.selectedBall
    }

    func applySettings(_ s: Settings) {
        sound.enabled = s.sfxOn
        sound.volume = s.sfxVolume
        music.enabled = s.musicOn
        music.volume = s.musicVolume
        haptics.enabled = s.hapticsOn
        controller.world.sensitivity = s.sensitivity
        controller.quality = s.quality
    }

    /// `g.settings.update { it.copy(...) }; g.applySettings(g.settings.state.value)`.
    func updateSettings(_ f: (inout Settings) -> Void) {
        settings.update { s in
            var c = s
            f(&c)
            return c
        }
        applySettings(settings.state)
    }
}

/// Android `BallsApp.onCreate`: kick off procedural texture generation as early as possible.
enum BallsApp {
    @MainActor
    static func onCreate() {
        // TextureCache.dir defaults to Caches (tex_<name>_v3.bin).
        TextureCache.start()
        ThumbCache.pixelSize = Int((100 * UIScreen.main.scale).rounded())
        _ = AppGraph.shared
    }
}
