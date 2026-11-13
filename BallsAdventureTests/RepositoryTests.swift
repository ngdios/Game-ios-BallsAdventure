import XCTest
import GameKit
@testable import BallsAdventure

/// Saves use the Android SharedPreferences keys and encodings ("progress" / "settings" files).
final class RepositoryTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "BallsAdventureTests.\(UUID().uuidString)")!
    }

    private func progressPrefs() -> Prefs { Prefs(name: "progress", defaults: defaults) }
    private func settingsPrefs() -> Prefs { Prefs(name: "settings", defaults: defaults) }

    func testFreshProgress() {
        let r = ProgressRepository(prefs: progressPrefs())
        let p = r.state
        XCTAssertEqual(p.highestUnlocked, 1)
        XCTAssertEqual(p.currentLevel, 1)
        XCTAssertEqual(p.coins, 0)
        XCTAssertEqual(p.unlockedBalls, 1)
        XCTAssertEqual(p.stars.count, LevelGenerator.MAX_LEVEL + 1)
        XCTAssertTrue(p.isLevelUnlocked(1))
        XCTAssertFalse(p.isLevelUnlocked(2))
        XCTAssertTrue(p.isBallUnlocked(0))
        XCTAssertFalse(p.isBallUnlocked(1))
        XCTAssertEqual(p.unlockedBallCount, 1)
        XCTAssertEqual(p.totalStars, 0)
    }

    func testCompleteLevelAndEncodings() {
        let r = ProgressRepository(prefs: progressPrefs())
        r.completeLevel(1, 3, 25)
        r.completeLevel(1, 2, 5) // fewer stars never overwrite
        r.completeLevel(2, 1, 4)
        XCTAssertEqual(r.state.starsFor(1), 3)
        XCTAssertEqual(r.state.starsFor(2), 1)
        XCTAssertEqual(r.state.highestUnlocked, 3)
        XCTAssertEqual(r.state.currentLevel, 3)
        XCTAssertEqual(r.state.coins, 34)
        XCTAssertEqual(r.state.totalStars, 4)
        XCTAssertEqual(r.state.version, 3)
        let stars = defaults.string(forKey: "progress.stars")!
        XCTAssertEqual(stars.count, LevelGenerator.MAX_LEVEL + 1)
        XCTAssertTrue(stars.hasPrefix("0310"))
        XCTAssertEqual(defaults.integer(forKey: "progress.highest"), 3)
        XCTAssertEqual(defaults.integer(forKey: "progress.coins"), 34)
        XCTAssertEqual(defaults.integer(forKey: "progress.currentLevel"), 3)
        XCTAssertEqual((defaults.object(forKey: "progress.unlockedBallsL") as? NSNumber)?.int64Value, 1)
        // reload
        let again = ProgressRepository(prefs: progressPrefs())
        XCTAssertEqual(again.state.stars, r.state.stars)
        XCTAssertEqual(again.state.highestUnlocked, 3)
        XCTAssertEqual(again.state.coins, 34)
    }

    func testLastLevelStaysAtMax() {
        let r = ProgressRepository(prefs: progressPrefs())
        r.completeLevel(LevelGenerator.MAX_LEVEL, 2, 0)
        XCTAssertEqual(r.state.currentLevel, LevelGenerator.MAX_LEVEL)
        XCTAssertEqual(r.state.highestUnlocked, LevelGenerator.MAX_LEVEL)
    }

    func testAdUnlocksSkipAndBalls() {
        let r = ProgressRepository(prefs: progressPrefs())
        r.unlockLevel(40)
        r.unlockLevel(7)
        r.unlockLevel(40) // already unlocked: no change
        r.skipLevel(7)
        XCTAssertEqual(defaults.string(forKey: "progress.adUnlocked"), "40,7,8")
        XCTAssertTrue(r.state.isLevelUnlocked(8))
        XCTAssertEqual(r.state.currentLevel, 8)
        r.selectBall(5) // locked: ignored
        XCTAssertEqual(r.state.selectedBall, 0)
        r.unlockBall(5)
        r.unlockBall(31)
        r.selectBall(5)
        XCTAssertEqual(r.state.selectedBall, 5)
        XCTAssertTrue(r.state.isBallUnlocked(31))
        XCTAssertEqual(r.state.unlockedBallCount, 3)
        XCTAssertEqual(r.state.unlockedBalls, 1 | (1 << 5) | (1 << 31))
        let again = ProgressRepository(prefs: progressPrefs())
        XCTAssertEqual(again.state.adUnlocked, [40, 7, 8])
        XCTAssertEqual(again.state.selectedBall, 5)
        XCTAssertEqual(again.state.unlockedBalls, r.state.unlockedBalls)
        r.setCurrentLevel(99_999)
        XCTAssertEqual(r.state.currentLevel, LevelGenerator.MAX_LEVEL)
        r.reset()
        XCTAssertEqual(r.state.currentLevel, 1)
        XCTAssertNil(defaults.object(forKey: "progress.stars"))
        XCTAssertEqual(ProgressRepository(prefs: progressPrefs()).state.unlockedBalls, 1)
    }

    /// Android loads the legacy Int key "unlockedBalls" when "unlockedBallsL" is absent, and clamps bad values.
    func testLegacyAndMalformedValues() {
        defaults.set(-2147483643, forKey: "progress.unlockedBalls") // 0x80000005 as a signed Int
        defaults.set("3x9-1", forKey: "progress.stars")
        defaults.set("12,,abc,12,5", forKey: "progress.adUnlocked")
        defaults.set(0, forKey: "progress.highest")
        defaults.set(5000, forKey: "progress.currentLevel")
        let p = ProgressRepository(prefs: progressPrefs()).state
        XCTAssertEqual(p.unlockedBalls, 0x8000_0005)
        XCTAssertEqual(Array(p.stars.prefix(6)), [3, 3, 3, 0, 1, 0]) // "x" and "9" clamp to 3, "-" to 0
        XCTAssertEqual(p.adUnlocked, [12, 5])
        XCTAssertEqual(p.highestUnlocked, 1)
        XCTAssertEqual(p.currentLevel, LevelGenerator.MAX_LEVEL)
    }

    func testSettingsDefaultsAndPersistence() {
        let r = SettingsRepository(prefs: settingsPrefs())
        XCTAssertEqual(r.state, Settings())
        XCTAssertEqual(r.state.musicVolume, 0.8)
        XCTAssertTrue(r.state.levelsMap)
        r.update { $0.copy(musicOn: false, sfxVolume: 0.25, sensitivity: 1.6, quality: 2, onboardingDone: true) }
        r.edit { $0.levelsMap.toggle() }
        XCTAssertEqual(defaults.object(forKey: "settings.musicOn") as? Bool, false)
        XCTAssertEqual((defaults.object(forKey: "settings.sfxVolume") as? NSNumber)?.floatValue, 0.25)
        XCTAssertEqual(defaults.integer(forKey: "settings.quality"), 2)
        let again = SettingsRepository(prefs: settingsPrefs()).state
        XCTAssertFalse(again.musicOn)
        XCTAssertEqual(again.sfxVolume, 0.25)
        XCTAssertEqual(again.sensitivity, 1.6)
        XCTAssertEqual(again.quality, 2)
        XCTAssertTrue(again.onboardingDone)
        XCTAssertFalse(again.levelsMap)
        XCTAssertTrue(again.sfxOn)
    }

    func testBallCatalog() {
        XCTAssertEqual(BallCatalog.count, 32)
        for (i, b) in BallCatalog.balls.enumerated() { XCTAssertEqual(b.id, i) }
        XCTAssertEqual(BallCatalog[4].name, "Chrome")
        XCTAssertEqual(BallCatalog[4].metalTint, [0.92, 0.95, 1.0])
        XCTAssertEqual(BallCatalog[99].name, "Lagoon Marble")
        XCTAssertEqual(BallCatalog[-1].id, 0)
        XCTAssertEqual(BallCatalog[2].gloss, 40)
        XCTAssertEqual(BallCatalog[8].gloss, 18)
        XCTAssertEqual(BallCatalog[0].emissive, 0)
        XCTAssertEqual(BallCatalog[12].rarity, .LEGENDARY)
        XCTAssertEqual(Rarity.EPIC.label, "EPIC")
        XCTAssertEqual(Rarity.LEGENDARY.color, 0xFFFFC21F)
    }
}
