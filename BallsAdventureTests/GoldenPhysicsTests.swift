import XCTest
import GameKit
@testable import BallsAdventure

/// Scripted GameWorld sessions (attract, store spin, ready, steering with varying dt incl. the 0.05 s cap,
/// slow-down/speed-up drags, autopilot through obstacles, falls, easy-level respawns, retries from checkpoints,
/// wins, forceFail) must reproduce the JVM run
/// bit for bit: per-frame state hash chain, listener events and effect requests (Golden/physics.json).
final class GoldenPhysicsTests: XCTestCase {
    private let sampleKeys = ["st", "t", "stt", "s", "u", "y", "vs", "vc", "vp", "vy", "bo", "hc", "c"]

    private func firstSampleDiff(_ golden: [[String: Any]], _ mine: [[String: Any]]) -> String {
        for (i, g) in golden.enumerated() {
            guard i < mine.count else { return "sample \(i) missing on iOS" }
            let m = mine[i]
            var diffs: [String] = []
            for k in sampleKeys where Golden.str(g[k]) != Golden.str(m[k]) { diffs.append("\(k) android=\(Golden.str(g[k])) ios=\(Golden.str(m[k]))") }
            if Golden.str(g["g"]) != Golden.str(m["g"]) { diffs.append("grounded") }
            if (g["q"] as? [Int]) != (m["q"] as? [Int]) { diffs.append("q") }
            if (g["pos"] as? [Int]) != (m["pos"] as? [Int]) { diffs.append("pos") }
            if !diffs.isEmpty { return "first differing sample at frame \(Golden.str(g["f"])): " + diffs.joined(separator: ", ") }
        }
        return "samples equal (difference after the last sample)"
    }

    func testScriptedTracesMatchAndroid() {
        let root = Golden.json("physics") as! [String: Any]
        let traces = root["traces"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(traces.count, 56)
        for g in traces {
            let n = g["n"] as! Int
            let mode = g["mode"] as! Int
            let sens = Float(bitPattern: UInt32(bitPattern: Int32(g["sens"] as! Int)))
            let r = Golden.trace(n, sens, g["maxFrames"] as! Int, mode)
            let tag = "level \(n) mode \(mode)"
            XCTAssertEqual(r.frames, g["frames"] as? Int, "\(tag) frames")
            XCTAssertEqual(r.retries, g["retries"] as? Int, "\(tag) retries")
            XCTAssertEqual(r.events, g["events"] as? Int, "\(tag) event count")
            XCTAssertEqual(r.eventHash, g["eventHash"] as? String, "\(tag) events")
            XCTAssertEqual(r.fx, g["fx"] as? Int, "\(tag) effect count")
            XCTAssertEqual(r.fxHash, g["fxHash"] as? String, "\(tag) effects")
            XCTAssertEqual(r.finalState, g["finalState"] as? Int, "\(tag) final state")
            XCTAssertEqual(r.stars, g["stars"] as? Int, "\(tag) stars")
            if r.chain != g["chain"] as? String {
                XCTFail("\(tag) state chain differs; " + firstSampleDiff(g["samples"] as! [[String: Any]], r.samples))
            }
        }
    }

    /// Port of the Android `easyLevelsWinWithoutInput` run, compared frame by frame with the JVM.
    func testNoInputRunsMatchAndroid() {
        let root = Golden.json("physics") as! [String: Any]
        let runs = root["noInput"] as! [[String: Any]]
        XCTAssertEqual(runs.count, 10)
        for g in runs {
            let n = g["n"] as! Int
            let r = Golden.noInputTrace(n)
            XCTAssertEqual(r.frames, g["frames"] as? Int, "level \(n) frames")
            XCTAssertEqual(Golden.bits(r.t), g["t"] as? Int, "level \(n) time")
            XCTAssertEqual(r.state, g["state"] as? Int, "level \(n) state")
            XCTAssertEqual(r.stars, g["stars"] as? Int, "level \(n) stars")
            XCTAssertEqual(r.coins, g["coins"] as? Int, "level \(n) coins")
            XCTAssertEqual(r.chain, g["chain"] as? String, "level \(n) state chain")
            XCTAssertEqual(r.eventHash, g["eventHash"] as? String, "level \(n) events")
        }
    }
}
