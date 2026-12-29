import Foundation

// Port of Kotlin `data/BallCatalog.kt`.

enum Rarity: String, CaseIterable {
    case COMMON, RARE, EPIC, LEGENDARY

    var label: String { rawValue }

    /// Android 1.1: coin price of a one-day rental.
    var price: Int {
        switch self {
        case .COMMON: return 250
        case .RARE: return 600
        case .EPIC: return 1200
        case .LEGENDARY: return 2500
        }
    }

    var ordinal: Int { Rarity.allCases.firstIndex(of: self)! }

    /// ARGB, use with `Color(argb:)`.
    var color: UInt32 {
        switch self {
        case .COMMON: return 0xFF9FD8B5
        case .RARE: return 0xFF5FC2FF
        case .EPIC: return 0xFFC08BFF
        case .LEGENDARY: return 0xFFFFC21F
        }
    }
}

/// Cosmetic ball definitions. Every ball handles identically; only the look differs.
struct BallDef: Equatable {
    let id: Int
    let name: String
    /// 0..1 environment reflection strength.
    let reflect: Float
    /// Specular highlight strength.
    let spec: Float
    /// Multiplier for the emissive mask stored in the texture alpha.
    let emissive: Float
    /// Tint applied to reflections (metals).
    let metalTint: [Float]?
    /// Shininess exponent.
    let gloss: Float
    /// Extra glassy top coat (sharp highlight + fresnel reflection).
    let clearcoat: Float
    /// Soft fuzzy rim (felt, fur, fibres).
    let sheen: Float
    let rarity: Rarity

    init(_ id: Int, _ name: String, reflect: Float, spec: Float, emissive: Float = 0, metalTint: [Float]? = nil,
         gloss: Float = 48, clearcoat: Float = 0, sheen: Float = 0, rarity: Rarity = .COMMON) {
        self.id = id; self.name = name; self.reflect = reflect; self.spec = spec; self.emissive = emissive
        self.metalTint = metalTint; self.gloss = gloss; self.clearcoat = clearcoat; self.sheen = sheen; self.rarity = rarity
    }
}

enum BallCatalog {
    private static let GOLD: [Float] = [1.0, 0.78, 0.36]
    private static let STEEL: [Float] = [0.92, 0.95, 1.0]

    static let balls: [BallDef] = [
        BallDef(0, "Lagoon Marble", reflect: 0.18, spec: 1.0, gloss: 140, clearcoat: 0.9),
        BallDef(1, "Beach Ball", reflect: 0.06, spec: 0.8, gloss: 70, clearcoat: 0.35),
        BallDef(2, "Soccer", reflect: 0.04, spec: 0.45, gloss: 40),
        BallDef(3, "Golf", reflect: 0.06, spec: 0.7, gloss: 60, clearcoat: 0.3),
        BallDef(4, "Chrome", reflect: 0.9, spec: 1.5, metalTint: STEEL, gloss: 260, rarity: .RARE),
        BallDef(5, "Lava Core", reflect: 0.03, spec: 0.35, emissive: 1.8, gloss: 24, rarity: .EPIC),
        BallDef(6, "Ice Crystal", reflect: 0.35, spec: 1.3, gloss: 180, clearcoat: 0.8, rarity: .RARE),
        BallDef(7, "Watermelon", reflect: 0.08, spec: 0.8, gloss: 60, clearcoat: 0.4),
        BallDef(8, "Basketball", reflect: 0.02, spec: 0.3, gloss: 18),
        BallDef(9, "Tennis", reflect: 0.0, spec: 0.08, gloss: 8, sheen: 1),
        BallDef(10, "Oak Wood", reflect: 0.05, spec: 0.5, gloss: 50, clearcoat: 0.55),
        BallDef(11, "Galaxy", reflect: 0.15, spec: 1.0, emissive: 1.3, gloss: 160, clearcoat: 1, rarity: .EPIC),
        BallDef(12, "Royal Gold", reflect: 0.82, spec: 1.4, metalTint: GOLD, gloss: 150, rarity: .LEGENDARY),
        BallDef(13, "Jungle Camo", reflect: 0.02, spec: 0.2, gloss: 14, sheen: 0.3),
        BallDef(14, "Neon Grid", reflect: 0.2, spec: 0.9, emissive: 2.0, gloss: 120, clearcoat: 0.8, rarity: .EPIC),
        BallDef(15, "Eight Ball", reflect: 0.12, spec: 1.2, gloss: 200, clearcoat: 1, rarity: .RARE),
        BallDef(16, "Volleyball", reflect: 0.03, spec: 0.5, gloss: 36),
        BallDef(17, "Bowling Ball", reflect: 0.2, spec: 1.3, gloss: 220, clearcoat: 1, rarity: .RARE),
        BallDef(18, "Disco Ball", reflect: 0.92, spec: 1.6, metalTint: STEEL, gloss: 300, rarity: .LEGENDARY),
        BallDef(19, "Planet Earth", reflect: 0.08, spec: 0.9, emissive: 0.6, gloss: 90, rarity: .LEGENDARY),
        BallDef(20, "Moon Rock", reflect: 0.0, spec: 0.1, gloss: 10, rarity: .EPIC),
        BallDef(21, "Peppermint", reflect: 0.12, spec: 1.2, gloss: 160, clearcoat: 1, rarity: .RARE),
        BallDef(22, "Baseball", reflect: 0.02, spec: 0.3, gloss: 26),
        BallDef(23, "Pumpkin", reflect: 0.04, spec: 0.6, gloss: 40, clearcoat: 0.2),
        BallDef(24, "Zebra", reflect: 0.02, spec: 0.25, gloss: 20, sheen: 0.5, rarity: .RARE),
        BallDef(25, "Cheetah", reflect: 0.02, spec: 0.25, gloss: 20, sheen: 0.5, rarity: .RARE),
        BallDef(26, "Amethyst", reflect: 0.32, spec: 1.5, emissive: 0.5, gloss: 260, clearcoat: 1, rarity: .LEGENDARY),
        BallDef(27, "Ruby", reflect: 0.32, spec: 1.5, emissive: 0.5, gloss: 260, clearcoat: 1, rarity: .LEGENDARY),
        BallDef(28, "Rainbow", reflect: 0.1, spec: 1.1, gloss: 150, clearcoat: 0.9, rarity: .EPIC),
        BallDef(29, "Steel Plates", reflect: 0.7, spec: 1.2, metalTint: STEEL, gloss: 90, rarity: .EPIC),
        BallDef(30, "Coconut", reflect: 0.0, spec: 0.12, gloss: 12, sheen: 0.7),
        BallDef(31, "Ocean Wave", reflect: 0.25, spec: 1.1, gloss: 170, clearcoat: 0.9, rarity: .EPIC),
    ]

    /// Android 1.1: balls are kept forever by clearing a level. Ball 0 first, then by rarity, then by id.
    static let unlockOrder: [Int] = [balls[0].id] + balls.dropFirst().sorted {
        $0.rarity.ordinal != $1.rarity.ordinal ? $0.rarity.ordinal < $1.rarity.ordinal : $0.id < $1.id
    }.map { $0.id }

    private static let unlockLevels: [Int] = [0, 5, 15, 30, 50, 80, 115, 155, 200, 250, 310, 375, 445, 520, 600, 690,
                                              785, 885, 990, 1100, 1220, 1345, 1475, 1610, 1750, 1900, 2055, 2215, 2380, 2550, 2725, 2900]

    /// Level whose clear keeps ball [id] forever (0 = owned from the start).
    static let unlockLevel: [Int] = {
        var r = [Int](repeating: 0, count: balls.count)
        for (i, id) in unlockOrder.enumerated() { r[id] = unlockLevels[i] }
        return r
    }()

    /// Kotlin `operator fun get(id)`: `BallCatalog[id]`, falls back to ball 0.
    static subscript(_ id: Int) -> BallDef { id >= 0 && id < balls.count ? balls[id] : balls[0] }
    static var count: Int { balls.count }
}
