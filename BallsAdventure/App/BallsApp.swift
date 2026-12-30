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
    /// Android 1.1 reminders: notification permission and the queued local notifications.
    let reminders = ReminderCenter()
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
        // a one-day ball that ran out while the app was closed falls back to the default ball
        progress.expireRentals()
        controller.ballId = progress.state.selectedBall
    }

    func applySettings(_ s: Settings) {
        sound.enabled = s.sfxOn
        sound.volume = s.sfxVolume
        music.enabled = s.musicOn
        music.volume = s.musicVolume
        haptics.enabled = s.hapticsOn
        controller.world.sensitivity = s.sensitivity
        controller.world.ballSpeed = Settings.ballSpeedFactors[s.ballSpeed.coerceIn(0, 2)]
        controller.world.autoRun = true
        // Graphics: 0 Auto (adjusts by itself to keep the frame rate), 1 Low, 2 High. Takes effect at once,
        // except anti-aliasing (High only), which is set up when the 3D view is created at start-up.
        controller.quality = s.quality.coerceIn(0, 2)
    }

    /// Android 1.1: on the first Home or Onboarding screen, ask once for notification permission
    /// (700 ms after the screen shows) when notifications are on and the system has not been asked.
    func promptNotificationsOnce() {
        guard !settings.state.notifPrompted else { return }
        updateSettings { $0.notifPrompted = true }
        guard settings.state.notifications else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            await reminders.refreshStatus()
            if reminders.status == .notDetermined { await reminders.requestPermission() }
        }
    }

    /// The Notifications tile in Settings. On while allowed: turns them off. Otherwise turns them
    /// on, asking for permission, or opening iPhone Settings if permission was refused before.
    func toggleNotifications() {
        if settings.state.notifications && reminders.systemAllowed {
            updateSettings { $0.notifications = false }
            reminders.cancelAll()
            return
        }
        updateSettings { $0.notifications = true }
        Task { @MainActor in
            await reminders.refreshStatus()
            switch reminders.status {
            case .notDetermined: await reminders.requestPermission()
            case .denied: reminders.openSystemSettings()
            default: break
            }
        }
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
