import Foundation
import GameKit

// Android `ads/RewardedAdGateway.kt` defines the gateway seam plus `FakeRewardedAd`, a 3-second
// countdown "video" overlay. On iOS the seam is GameKit's `RewardedAdGateway` (`Ads.rewarded`):
// no fake ad is ever shown, the reward is granted straight away until a real ad network is plugged in.

/// Android placement strings.
extension AdPlacement {
    static let skipLevel: AdPlacement = "skip_level"
    static let unlockLevel: AdPlacement = "unlock_level"
    static let unlockBall: AdPlacement = "unlock_ball"
}

@MainActor
extension RewardedAdGateway {
    /// Kotlin `show(placement, onReward, onClosed)`: `onReward` runs only when the reward was earned.
    func show(_ placement: AdPlacement, onReward: @escaping () -> Void, onClosed: @escaping () -> Void = {}) {
        show(placement) { granted in
            if granted { onReward() }
            onClosed()
        }
    }
}

/// Ad wording. Without a real ad network nothing is watched, so labels say FREE (button art unchanged).
@MainActor
enum AdCopy {
    /// WatchAdDialog: "WATCH AD".
    static var watchAd: String { Ads.usesRealAds ? "WATCH AD" : "FREE" }

    /// Store: "WATCH AD TO UNLOCK".
    static var unlockBall: String { Ads.usesRealAds ? "WATCH AD TO UNLOCK" : "UNLOCK FOR FREE" }

    static func unlockLevelMessage(_ level: String) -> String {
        Ads.usesRealAds ? "Watch a short video to unlock level \(level)?" : "Unlock level \(level) for free?"
    }

    /// Store: the one-day ad rental (Android 1.1).
    static var rentBall: String { Ads.usesRealAds ? "WATCH AD · 1 DAY" : "FREE FOR 1 DAY" }

    static func rentBallMessage(_ name: String) -> String {
        Ads.usesRealAds ? "Watch a short video to use \(name) for one day?" : "Use \(name) for one day for free?"
    }

    static func unlockBallMessage(_ name: String) -> String {
        Ads.usesRealAds ? "Watch a short video to unlock \(name)?" : "Unlock \(name) for free?"
    }
}
