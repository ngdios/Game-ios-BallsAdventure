import Foundation

// Port of Kotlin `game/Level.kt`.

struct Coin {
    let s: Float
    let u: Float
    let y: Float
    init(_ s: Float, _ u: Float, _ y: Float) { self.s = s; self.u = u; self.y = y }
}

final class Level {
    let number: Int
    let track: Track
    let pieces: [Piece]
    let coins: [Coin]
    let speed: Float
    let difficulty: Float
    let easy: Bool
    let palette: Int

    let finish: FinishPiece
    var finishS: Float { finish.gateS }
    var endS: Float { finish.s1 }
    let checkpoints: [CheckpointPiece]

    init(number: Int, track: Track, pieces: [Piece], coins: [Coin], speed: Float, difficulty: Float, easy: Bool, palette: Int) {
        self.number = number
        self.track = track
        self.pieces = pieces
        self.coins = coins
        self.speed = speed
        self.difficulty = difficulty
        self.easy = easy
        self.palette = palette
        guard let f = pieces.last as? FinishPiece else { fatalError("Level must end with a FinishPiece") }
        finish = f
        checkpoints = pieces.compactMap { $0 as? CheckpointPiece }
        lanterns = pieces.compactMap { $0 as? LanternPiece }
    }

    /// Android 1.1 lantern bridges (ticked every step so their lights keep going out).
    let lanterns: [LanternPiece]

    func pieceAt(_ s: Float) -> Piece {
        if s <= pieces[0].s1 { return pieces[0] }
        var lo = 0
        var hi = pieces.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) >> 1
            if pieces[mid].s0 <= s { lo = mid } else { hi = mid - 1 }
        }
        return pieces[lo]
    }

    /// Absolute deck height at (s, u) or NaN when there is no deck there.
    func surfaceY(_ s: Float, _ u: Float, _ t: Float) -> Float {
        if s < -0.5 || s > endS { return .nan }
        let p = pieceAt(s)
        let off = p.surface(s, u, t)
        return off.isNaN ? .nan : track.y(s) + off
    }

    func reset() { for p in pieces { p.reset() } }
}
