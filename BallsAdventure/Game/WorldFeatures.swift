import Foundation
import GameKit

/// Android 1.1 additions laid over a generated level: in worlds 5–8, that world's signature obstacle. Only plain stretches are swapped, with their own random stream,
/// so the track, the other obstacles and the original generator's random sequence stay exactly as they were.
enum WorldFeatures {
    /// World of a palette index: 4 Snowy Peaks (ice), 5 Desert Oasis (dunes), 6 Lantern Night, 7 Candy Land.
    enum Signature { case ice, dunes, lantern, gumdrop }
    static func signature(_ palette: Int) -> Signature? {
        switch palette {
        case 4: return .ice
        case 5: return .dunes
        case 6: return .lantern
        case 7: return .gumdrop
        default: return nil
        }
    }

    static func apply(n: Int, track: Track, pieces: [Piece], coins: [Coin], speed: Float, d: Float,
                      palette: Int) -> (pieces: [Piece], coins: [Coin]) {
        let rng = Rng(Int64(n) * 6007 + 31337)
        var ps = pieces
        var cs = coins
        // plain stretches between the opening straight and the run-up to the finish
        var free: [Int] = []
        if ps.count > 4 {
            for i in 2..<(ps.count - 2) where type(of: ps[i]) == PlainPiece.self && ps[i].len >= 9 { free.append(i) }
        }
        // shuffle (Fisher–Yates on our own stream)
        if free.count > 1 {
            for i in stride(from: free.count - 1, to: 0, by: -1) { free.swapAt(i, rng.int(i + 1)) }
        }
        var used = Set<Int>()

        if let sig = signature(palette) {
            let want = Swift.min(free.count, 1 + (d > 0.4 ? 1 : 0) + (rng.chance(0.5) ? 1 : 0))
            var placed = 0
            for i in free where placed < want && !used.contains(i) {
                let p = ps[i]
                let made: Piece?
                switch sig {
                case .ice: made = IcePiece(p.s0, p.s1, p.width, p.rails)
                case .dunes:
                    made = DunePiece(p.s0, p.s1, Kt.max(p.width, 2.6), p.rails,
                                     amp: lerp(0.35, 0.7, d) + rng.range(-0.05, 0.05), waveLen: rng.range(3.6, 4.8))
                case .lantern:
                    made = LanternPiece(p.s0, p.s1, Kt.max(p.width, 2.4), lightSpeed: speed * lerp(0.5, 0.78, d))
                case .gumdrop: made = gumdrops(p, d, rng)
                }
                guard let np = made else { continue }
                ps[i] = np
                used.insert(i)
                placed += 1
                cs = fixCoins(cs, np, track)
            }
        }
        return (ps, cs)
    }

    @inline(__always) private static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    private static func gumdrops(_ p: Piece, _ d: Float, _ rng: Rng) -> Piece? {
        let w = Kt.max(p.width, 2.8)
        let r = lerp(0.45, 0.7, d)
        // always leave a lane wide enough for the ball beside each drop
        let lane = 2 * Phys.R + lerp(0.9, 0.5, d)
        let maxU = w * 0.5 - r - 0.05
        let minU = -w * 0.5 + lane + r
        if minU > maxU { return nil }
        var drops: [[Float]] = []
        var s = p.s0 + 2.5
        var side = rng.sign()
        while s < p.s1 - 2.5 {
            let u = side * rng.range(Kt.max(0, minU), maxU)
            drops.append([s, u, r])
            side = -side
            s += rng.range(lerp(3.6, 2.6, d), lerp(4.6, 3.4, d))
        }
        if drops.isEmpty { return nil }
        return GumdropPiece(p.s0, p.s1, w, p.rails, drops: drops)
    }

    /// Coins on a swapped piece follow its deck; coins inside a gumdrop or over a gap are dropped.
    private static func fixCoins(_ coins: [Coin], _ p: Piece, _ tr: Track) -> [Coin] {
        var out: [Coin] = []
        out.reserveCapacity(coins.count)
        for c in coins {
            if c.s < p.s0 || c.s > p.s1 { out.append(c); continue }
            if let g = p as? GumdropPiece,
               g.drops.contains(where: { let ds = c.s - $0[0], du = c.u - $0[1]; return ds * ds + du * du < ($0[2] + 0.45) * ($0[2] + 0.45) }) {
                continue
            }
            let off = p.surface(c.s, c.u, 0)
            if off.isNaN { continue }
            out.append(Coin(c.s, c.u, tr.y(c.s) + off + Phys.R + 0.1))
        }
        return out
    }

    /// Coins on a jump pad stretch: the ones in the jump's way become an arc over the gap.
}
