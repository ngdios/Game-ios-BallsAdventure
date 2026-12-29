import XCTest
import GameKit
@testable import BallsAdventure

/// Every one of the 3000 levels must match the JVM dump (Golden/levels.json) field for field:
/// params, piece types, piece params, coins, raw centreline samples, sampled centreline maths,
/// and a surface/spans/deck query grid over the whole track.
final class GoldenLevelsTests: XCTestCase {
    private static let keys = ["speed", "difficulty", "easy", "palette", "finishS", "endS", "checkpoints", "trackN", "trackLen",
                               "trackHash", "sampleHash", "types", "pieceHash", "coins", "coinHash", "gridHash"]

    func testAllLevelsMatchAndroid() {
        let root = Golden.json("levels") as! [String: Any]
        XCTAssertEqual(root["maxLevel"] as? Int, LevelGenerator.MAX_LEVEL)
        let levels = root["levels"] as! [[String: Any]]
        XCTAssertEqual(levels.count, LevelGenerator.MAX_LEVEL)
        var mismatches = 0
        var firstBad: [String] = []
        for g in levels {
            let n = g["n"] as! Int
            let mine = Golden.levelFingerprint(n)
            var bad: [String] = []
            for k in Self.keys where Golden.str(g[k]) != mine[k] { bad.append("\(k): android=\(Golden.str(g[k])) ios=\(mine[k] ?? "nil")") }
            if !bad.isEmpty {
                mismatches += 1
                if firstBad.count < 10 { firstBad.append("level \(n): " + bad.joined(separator: "; ")) }
            }
        }
        XCTAssertEqual(mismatches, 0, "levels differing from Android:\n" + firstBad.joined(separator: "\n"))
    }

    /// Full piece and coin lists for a few levels (readable diffs when a hash above fails).
    func testDetailLevelsMatchAndroid() {
        let list = Golden.json("levels_detail") as! [[String: Any]]
        XCTAssertFalse(list.isEmpty)
        for g in list {
            let n = g["n"] as! Int
            let l = LevelGenerator.generate(n, features: false)
            let pieces = g["pieceList"] as! [[String: Any]]
            XCTAssertEqual(pieces.count, l.pieces.count, "level \(n) piece count")
            for (i, gp) in pieces.enumerated() where i < l.pieces.count {
                let p = l.pieces[i]
                XCTAssertEqual(gp["t"] as? String, String(Golden.typeChar(p)), "level \(n) piece \(i) type")
                XCTAssertEqual((gp["s0"] as! NSNumber).floatValue, p.s0, "level \(n) piece \(i) s0")
                XCTAssertEqual((gp["s1"] as! NSNumber).floatValue, p.s1, "level \(n) piece \(i) s1")
                XCTAssertEqual((gp["w"] as! NSNumber).floatValue, p.width, "level \(n) piece \(i) width")
                XCTAssertEqual(gp["rails"] as? Bool, p.rails, "level \(n) piece \(i) rails")
                let gpar = (gp["p"] as! [NSNumber]).map { $0.floatValue }
                XCTAssertEqual(gpar, Golden.params(p), "level \(n) piece \(i) params")
            }
            let coins = g["coinList"] as! [[NSNumber]]
            XCTAssertEqual(coins.count, l.coins.count, "level \(n) coin count")
            for (i, c) in coins.enumerated() where i < l.coins.count {
                XCTAssertEqual(c.map { $0.floatValue }, [l.coins[i].s, l.coins[i].u, l.coins[i].y], "level \(n) coin \(i)")
            }
        }
    }

    func testDifficultyCurveMatchesAndroid() {
        let bitsList = Golden.json("difficulty") as! [Int]
        XCTAssertEqual(bitsList.count, 3002)
        for (n, b) in bitsList.enumerated() where Golden.bits(LevelGenerator.difficulty(n)) != b {
            XCTFail("difficulty(\(n)) = \(LevelGenerator.difficulty(n)), android bits \(b)")
        }
        // Android 1.0 had four worlds; 1.1 has eight (Snowy Peaks, Desert Oasis, Lantern Night, Candy Land added).
        for n in 1...LevelGenerator.MAX_LEVEL where LevelGenerator.classicPalette(n) != ((n - 1) / 100) % 4 { XCTFail("palette \(n)") }
        for n in 1...LevelGenerator.MAX_LEVEL where LevelGenerator.palette(n) != ((n - 1) / 100) % 8 { XCTFail("1.1 palette \(n)") }
        XCTAssertEqual(Palette.all.count, LevelGenerator.WORLDS)
    }
}
