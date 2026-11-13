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

    func isLevelUnlocked(_ n: Int) -> Bool { n <= highestUnlocked || adUnlocked.contains(n) }
    func isBallUnlocked(_ id: Int) -> Bool { id == 0 || (unlockedBalls &>> Int64(id)) & 1 == 1 }
    var unlockedBallCount: Int { unlockedBalls.nonzeroBitCount }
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
            currentLevel: prefs.int("currentLevel", 1).coerceIn(1, LevelGenerator.MAX_LEVEL)
        )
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
    }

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
    func selectBall(_ id: Int) { let p = state; if p.isBallUnlocked(id) { save(p.copy(selectedBall: id)) } }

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
