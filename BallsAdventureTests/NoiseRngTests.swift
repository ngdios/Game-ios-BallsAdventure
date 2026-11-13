import XCTest
import GameKit
@testable import BallsAdventure

/// `Noise` (hash, value, fbm, n1, value3, fbm3, len) and `Rng` must be bit-exact with the JVM (Golden/noise.json).
final class NoiseRngTests: XCTestCase {
    private typealias H = Golden.H
    private let g = Golden.json("noise") as! [String: Any]

    func testHashMatchesAndroid() {
        var hh = H()
        for x in stride(from: -50, through: 50, by: 7) {
            for y in stride(from: -40, through: 40, by: 9) {
                for seed in [0, 1, 7, 31, 104729, -5, 2147483647, -2147483648] { hh.f(Noise.hash(x, y, seed)) }
            }
        }
        for i in 0..<2000 { hh.f(Noise.hash(i * 7919, -i * 104729, i * 31)) }
        XCTAssertEqual(hh.hex, g["hash"] as? String)
        let samples = (0..<8).map { Golden.bits(Noise.hash($0 * 3 - 7, $0 * $0, 11)) }
        XCTAssertEqual(samples, g["hashSamples"] as? [Int])
    }

    func testValueNoiseMatchesAndroid() {
        var vh = H()
        for i in 0..<4000 {
            let x = Golden.genF(i, 7919, 10007, 997, 5)
            let y = Golden.genF(i, 104729, 9973, 613, 8)
            for period in [1, 2, 3, 8, 16] { vh.f(Noise.value(x, y, period, i % 13 - 6)) }
        }
        XCTAssertEqual(vh.hex, g["value"] as? String)
    }

    func testFbmMatchesAndroid() {
        var fh = H()
        for i in 0..<3000 {
            let u = Golden.genF(i, 31, 101, 101, 0)
            let v = Golden.genF(i, 7, 103, 103, 0)
            let bp = [2, 3, 4, 6, 8, 16, 32, 64][i % 8]
            let oct = 1 + i % 6
            fh.f(Noise.fbm(u, v, bp, oct, i % 200, i % 3 == 0 ? 0.55 : 0.5))
            fh.f(Noise.fbm(u * 0.25, v, bp, oct, 77))
        }
        XCTAssertEqual(fh.hex, g["fbm"] as? String)
    }

    func testN1MatchesAndroid() {
        var nh = H()
        for i in 0..<5000 { nh.f(Noise.n1(Golden.genF(i, 7919, 10007, 37, 130), i % 5)) }
        XCTAssertEqual(nh.hex, g["n1"] as? String)
    }

    func testValue3Fbm3LenMatchAndroid() {
        var v3 = H()
        for i in 0..<3000 {
            let x = Golden.genF(i, 7919, 10007, 997, 5)
            let y = Golden.genF(i, 104729, 9973, 613, 8)
            let z = Golden.genF(i, 31, 1009, 211, 2)
            v3.f(Noise.value3(x, y, z, i % 17))
            v3.f(Noise.fbm3(x, y, z, 1 + i % 5, i % 60))
            v3.f(Noise.len(x, y, z))
        }
        XCTAssertEqual(v3.hex, g["value3"] as? String)
    }

    func testRngMatchesAndroid() {
        let list = g["rng"] as! [[String: Any]]
        XCTAssertEqual(list.count, 10)
        for e in list {
            let seed = Int64(e["seed"] as! String)!
            let r = Rng(seed)
            let longs = (0..<6).map { _ in String(r.nextLong()) }
            XCTAssertEqual(longs, e["longs"] as? [String], "seed \(seed) nextLong")
            let nexts = (0..<6).map { _ in Golden.bits(r.next()) }
            XCTAssertEqual(nexts, e["nexts"] as? [Int], "seed \(seed) next")
            var rh = H()
            for _ in 0..<500 {
                rh.f(r.range(-3, 5)); rh.i(r.int(7)); rh.i(r.int(1000)); rh.b(r.chance(0.3)); rh.f(r.sign()); rh.f(r.next())
            }
            XCTAssertEqual(rh.hex, e["mix"] as? String, "seed \(seed) mixed calls")
        }
    }

    /// Level seeds: Kotlin `Rng(n * 7919L + 104729L)` through the Int convenience initialiser.
    func testIntSeedEqualsLongSeed() {
        for n in [1, 2, 3000] {
            let a = Rng(n * 7919 + 104729), b = Rng(Int64(n) * 7919 + 104729)
            for _ in 0..<10 { XCTAssertEqual(a.nextLong(), b.nextLong()) }
        }
    }
}
