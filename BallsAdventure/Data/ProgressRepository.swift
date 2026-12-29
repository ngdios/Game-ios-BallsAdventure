import Foundation
import Observation
import GameKit

// Port of Kotlin `data/ProgressRepository.kt`. SharedPreferences "progress" → GameKit `Prefs(name: "progress")`
// with the same keys and encodings: "stars" is a '0'..'3' digit string indexed by level (index 0 unused),
// "adUnlocked" a CSV list in insertion order, "unlockedBallsL" a Long bitmask (legacy Int "unlockedBalls").

struct Progress: Equatable {
    /// Highest level unlocked by playing (levels 1..highest are open).
    var highestUnlocked: Int = 1
    /// Levels unlocked early by watching an ad (Kotlin LinkedHashSet: unique, insertion order).
    var adUnlocked: [Int] = []
    /// Stars per level (index = level), 0..3.
    var stars: [UInt8] = [UInt8](repeating: 0, count: LevelGenerator.MAX_LEVEL + 1)
    var coins: Int = 0
    var selectedBall: Int = 0
    /// Bitmask of unlocked balls. Ball 0 is always unlocked.
    var unlockedBalls: Int64 = 1
    /// Level started by the big PLAY button.
    var currentLevel: Int = 1
    /// Bumps on every change (Compose needed it; harmless here).
    var version: Int = 0
    /// Android 1.1: ball id -> rental expiry (epoch ms). Coins or an ad rent a ball for one day.
    var ballRentals: [Int: Int64] = [:]
    /// Android 1.1: daily reward streak and the epoch day it was last claimed.
    var dailyStreak: Int = 0
    var lastDailyDay: Int64 = 0
    /// Android 1.1: chapters (0-based, 100 levels each) whose star chest was opened.
    var openedChests: [Int] = []

    static let RENTAL_MS: Int64 = 86_400_000
    static let DAILY_REWARDS: [Int] = [50, 75, 100, 150, 200, 300, 500]
    static let CHEST_STARS = 180
    static var chapters: Int { (LevelGenerator.MAX_LEVEL + 99) / 100 }
    static func chestReward(_ chapter: Int) -> Int { Swift.min(1000 + 250 * chapter, 3000) }

    func isLevelUnlocked(_ n: Int) -> Bool { n <= highestUnlocked || adUnlocked.contains(n) }
    /// Owned forever: ball 0, balls unlocked by an older iOS build, or (Android 1.1) its unlock level cleared.
    func isBallUnlocked(_ id: Int) -> Bool {
        if id == 0 || (id >= 0 && id < 64 && (unlockedBalls &>> Int64(id)) & 1 == 1) { return true }
        guard id >= 0 && id < BallCatalog.count else { return false }
        let l = BallCatalog.unlockLevel[id]
        if l == 0 { return true }
        if l > LevelGenerator.MAX_LEVEL { return false }
        return highestUnlocked > l || starsFor(l) > 0
    }
    var unlockedBallCount: Int { (0..<BallCatalog.count).filter { isBallUnlocked($0) }.count }
    /// Milliseconds left on a rental, 0 when none (or when the clock was moved back more than a day).
    func rentalLeft(_ id: Int, _ nowMs: Int64) -> Int64 {
        guard let exp = ballRentals[id] else { return 0 }
        let left = exp - nowMs
        return left >= 1 && left < Progress.RENTAL_MS + 1 ? left : 0
    }
    func isBallUsable(_ id: Int, _ nowMs: Int64) -> Bool { isBallUnlocked(id) || rentalLeft(id, nowMs) > 0 }
    /// Daily reward day (1..7) claimable on [today], 0 when already claimed today.
    func dailyDay(_ today: Int64) -> Int {
        if lastDailyDay == today { return 0 }
        if lastDailyDay == today - 1 { return dailyStreak % 7 + 1 }
        return 1
    }
    func chapterStars(_ chapter: Int) -> Int {
        var t = 0
        for n in (chapter * 100 + 1)...(chapter * 100 + 100) { t += starsFor(n) }
        return t
    }
    func canOpenChest(_ chapter: Int) -> Bool { !openedChests.contains(chapter) && chapterStars(chapter) >= Progress.CHEST_STARS }
    func starsFor(_ n: Int) -> Int { n >= 1 && n <= LevelGenerator.MAX_LEVEL ? Int(stars[n]) : 0 }
    var totalStars: Int { stars.reduce(0) { $0 + Int($1) } }

    /// Kotlin data-class `copy(...)`.
    func copy(highestUnlocked: Int? = nil, adUnlocked: [Int]? = nil, stars: [UInt8]? = nil, coins: Int? = nil,
              selectedBall: Int? = nil, unlockedBalls: Int64? = nil, currentLevel: Int? = nil, version: Int? = nil) -> Progress {
        var p = self
        if let v = highestUnlocked { p.highestUnlocked = v }
        if let v = adUnlocked { p.adUnlocked = v }
        if let v = stars { p.stars = v }
        if let v = coins { p.coins = v }
        if let v = selectedBall { p.selectedBall = v }
        if let v = unlockedBalls { p.unlockedBalls = v }
        if let v = currentLevel { p.currentLevel = v }
        if let v = version { p.version = v }
        return p
    }
}

@Observable
final class ProgressRepository {
    private let prefs: Prefs
    /// Kotlin `state: StateFlow<Progress>` (read `state` directly; SwiftUI observes it).
    private(set) var state: Progress

    init(prefs: Prefs = Prefs(name: "progress")) {
        self.prefs = prefs
        self.state = ProgressRepository.load(prefs)
    }

    private static func load(_ prefs: Prefs) -> Progress {
        let starStr = prefs.string("stars", "")
        var stars = [UInt8](repeating: 0, count: LevelGenerator.MAX_LEVEL + 1)
        for (i, ch) in starStr.utf16.enumerated() where i < stars.count {
            stars[i] = UInt8((Int(ch) - 48).coerceIn(0, 3))
        }
        // split(',').mapNotNull { it.toIntOrNull() }.toSet()
        var ad: [Int] = []
        for part in prefs.string("adUnlocked", "").split(separator: ",", omittingEmptySubsequences: false) {
            if let v = Int32(part), !ad.contains(Int(v)) { ad.append(Int(v)) }
        }
        let highest = prefs.int("highest", 1).coerceIn(1, LevelGenerator.MAX_LEVEL)
        let balls = (prefs.contains("unlockedBallsL")
            ? prefs.long("unlockedBallsL", 1)
            : Int64(Int32(truncatingIfNeeded: prefs.int("unlockedBalls", 1))) & 0xFFFF_FFFF) | 1
        return Progress(
            highestUnlocked: highest,
            adUnlocked: ad,
            stars: stars,
            coins: prefs.int("coins", 0),
            selectedBall: prefs.int("selectedBall", 0),
            unlockedBalls: balls,
            currentLevel: prefs.int("currentLevel", 1).coerceIn(1, LevelGenerator.MAX_LEVEL),
            ballRentals: decodeRentals(prefs.string("ballRentals", "")),
            dailyStreak: Swift.max(0, prefs.int("dailyStreak", 0)),
            lastDailyDay: prefs.long("lastDailyDay", 0),
            openedChests: prefs.string("openedChests", "").split(separator: ",").compactMap { Int($0) }
        )
    }

    private static func decodeRentals(_ str: String) -> [Int: Int64] {
        var r: [Int: Int64] = [:]
        for part in str.split(separator: ",") {
            let kv = part.split(separator: ":")
            if kv.count == 2, let id = Int(kv[0]), let exp = Int64(kv[1]), id >= 0 && id < BallCatalog.count { r[id] = exp }
        }
        return r
    }

    private func save(_ p: Progress) {
        state = p.copy(version: p.version + 1)
        var sb = ""
        sb.reserveCapacity(p.stars.count)
        for b in p.stars { sb.unicodeScalars.append(Unicode.Scalar(UInt8(48) &+ b)) }
        prefs.set("highest", p.highestUnlocked)
        prefs.set("adUnlocked", p.adUnlocked.map { String($0) }.joined(separator: ","))
        prefs.set("stars", sb)
        prefs.set("coins", p.coins)
        prefs.set("selectedBall", p.selectedBall)
        prefs.set("unlockedBallsL", p.unlockedBalls)
        prefs.set("currentLevel", p.currentLevel)
        prefs.set("ballRentals", p.ballRentals.keys.sorted().map { "\($0):\(p.ballRentals[$0]!)" }.joined(separator: ","))
        prefs.set("dailyStreak", p.dailyStreak)
        prefs.set("lastDailyDay", p.lastDailyDay)
        prefs.set("openedChests", p.openedChests.map { String($0) }.joined(separator: ","))
    }

    static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)) }
    static func today() -> Int64 { Int64(Days.epochDay()) }

    private static func adding(_ list: [Int], _ n: Int) -> [Int] { list.contains(n) ? list : list + [n] }

    func completeLevel(_ n: Int, _ stars: Int, _ coins: Int) {
        let p = state
        var st = p.stars
        if stars > Int(st[n]) { st[n] = UInt8(truncatingIfNeeded: stars) }
        let next = (n + 1).coerceAtMost(LevelGenerator.MAX_LEVEL)
        save(p.copy(
            highestUnlocked: Swift.max(p.highestUnlocked, next),
            stars: st,
            coins: p.coins + coins,
            currentLevel: next
        ))
    }

    func unlockLevel(_ n: Int) { let p = state; if !p.isLevelUnlocked(n) { save(p.copy(adUnlocked: Self.adding(p.adUnlocked, n))) } }
    func setCurrentLevel(_ n: Int) { let p = state; save(p.copy(currentLevel: n.coerceIn(1, LevelGenerator.MAX_LEVEL))) }
    func unlockBall(_ id: Int) { let p = state; save(p.copy(unlockedBalls: p.unlockedBalls | (Int64(1) &<< Int64(id)))) }
    func selectBall(_ id: Int, nowMs: Int64 = ProgressRepository.nowMs()) {
        let p = state
        if p.isBallUsable(id, nowMs) && p.selectedBall != id { save(p.copy(selectedBall: id)) }
    }

    /// One-day rental (the reward of the store's ad).
    func rentBall(_ id: Int, nowMs: Int64 = ProgressRepository.nowMs()) {
        var p = state
        guard id >= 0 && id < BallCatalog.count, !p.isBallUnlocked(id) else { return }
        p.ballRentals[id] = nowMs + Progress.RENTAL_MS
        save(p)
    }

    /// Spends coins on a one-day rental. False when there are not enough coins.
    @discardableResult
    func buyBall(_ id: Int, nowMs: Int64 = ProgressRepository.nowMs()) -> Bool {
        var p = state
        guard id >= 0 && id < BallCatalog.count, !p.isBallUnlocked(id) else { return false }
        let price = BallCatalog[id].rarity.price
        guard p.coins >= price else { return false }
        p.coins -= price
        p.ballRentals[id] = nowMs + Progress.RENTAL_MS
        save(p)
        return true
    }

    /// Drops expired rentals; falls back to ball 0 when the selected ball is no longer usable.
    func expireRentals(nowMs: Int64 = ProgressRepository.nowMs()) {
        var p = state
        let keep = p.ballRentals.filter { !p.isBallUnlocked($0.key) && p.rentalLeft($0.key, nowMs) > 0 }
        var changed = keep.count != p.ballRentals.count
        p.ballRentals = keep
        if !p.isBallUsable(p.selectedBall, nowMs) { p.selectedBall = 0; changed = true }
        if changed { save(p) }
    }

    /// Claims today's daily reward. Returns the coins granted (0 if already claimed).
    @discardableResult
    func claimDaily(today: Int64 = ProgressRepository.today()) -> Int {
        var p = state
        let day = p.dailyDay(today)
        if day == 0 { return 0 }
        let reward = Progress.DAILY_REWARDS[day - 1]
        p.dailyStreak = p.lastDailyDay == today - 1 ? p.dailyStreak + 1 : 1
        p.lastDailyDay = today
        p.coins += reward
        save(p)
        return reward
    }

    /// Opens a chapter's star chest. Returns the coins granted (0 if locked or already open).
    @discardableResult
    func openChest(_ chapter: Int) -> Int {
        var p = state
        guard chapter >= 0 && chapter < Progress.chapters, p.canOpenChest(chapter) else { return 0 }
        let reward = Progress.chestReward(chapter)
        p.coins += reward
        p.openedChests.append(chapter)
        save(p)
        return reward
    }

    /// Skipping a level through an ad unlocks the next one without stars.
    func skipLevel(_ n: Int) {
        let p = state
        let next = (n + 1).coerceAtMost(LevelGenerator.MAX_LEVEL)
        save(p.copy(adUnlocked: Self.adding(p.adUnlocked, next), currentLevel: next))
    }

    func reset() {
        prefs.clearAll()
        state = Progress(version: state.version + 1)
    }
}
