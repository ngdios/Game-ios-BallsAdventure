import Foundation

// Port of Kotlin `engine/Palette.kt`.

/// Time-of-day lighting set; one per chapter of 100 levels (Android 1.1: eight worlds, values from the 1.1 build).
/// Colours are `SIMD3<Float>` so `pal.water[0]` (Kotlin FloatArray indexing) and `.x` both work.
final class Palette {
    let name: String
    let horizon: SIMD3<Float>
    let zenith: SIMD3<Float>
    let sunColor: SIMD3<Float>
    let skyAmb: SIMD3<Float>
    let groundAmb: SIMD3<Float>
    let fog: SIMD3<Float>
    let fogDensity: Float
    let water: SIMD3<Float>
    let waterDeep: SIMD3<Float>
    let clouds: Float
    /// Normalised sun direction (towards the sun).
    let sunDir: SIMD3<Float>

    init(_ name: String, horizon: SIMD3<Float>, zenith: SIMD3<Float>, sunColor: SIMD3<Float>, sunDir: SIMD3<Float>,
         skyAmb: SIMD3<Float>, groundAmb: SIMD3<Float>, fog: SIMD3<Float>, fogDensity: Float,
         water: SIMD3<Float>, waterDeep: SIMD3<Float>, clouds: Float) {
        self.name = name
        self.horizon = horizon; self.zenith = zenith; self.sunColor = sunColor
        self.skyAmb = skyAmb; self.groundAmb = groundAmb; self.fog = fog; self.fogDensity = fogDensity
        self.water = water; self.waterDeep = waterDeep; self.clouds = clouds
        let l = (sunDir[0] * sunDir[0] + sunDir[1] * sunDir[1] + sunDir[2] * sunDir[2]).squareRoot()
        self.sunDir = SIMD3<Float>(sunDir[0] / l, sunDir[1] / l, sunDir[2] / l)
    }

    private static func c(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> { SIMD3<Float>(r, g, b) }

    static let all: [Palette] = [
        Palette(
            "Morning Lagoon",
            horizon: c(1.0, 0.95, 0.70), zenith: c(0.36, 0.64, 0.95),
            sunColor: c(1.15, 1.04, 0.84), sunDir: c(-0.35, 0.84, -0.48),
            skyAmb: c(0.52, 0.60, 0.68), groundAmb: c(0.40, 0.40, 0.30),
            fog: c(0.97, 0.93, 0.76), fogDensity: 0.0052,
            water: c(0.30, 0.60, 0.52), waterDeep: c(0.08, 0.30, 0.30), clouds: 0.85
        ),
        Palette(
            "Bright Noon",
            horizon: c(0.82, 0.93, 0.99), zenith: c(0.24, 0.54, 0.95),
            sunColor: c(1.1, 1.07, 1.0), sunDir: c(0.3, 0.85, -0.42),
            skyAmb: c(0.55, 0.64, 0.74), groundAmb: c(0.38, 0.42, 0.38),
            fog: c(0.84, 0.92, 0.96), fogDensity: 0.0042,
            water: c(0.22, 0.64, 0.68), waterDeep: c(0.05, 0.30, 0.42), clouds: 0.7
        ),
        Palette(
            "Golden Sunset",
            horizon: c(1.0, 0.68, 0.42), zenith: c(0.38, 0.38, 0.64),
            sunColor: c(1.1, 0.74, 0.48), sunDir: c(-0.25, 0.22, -0.94),
            skyAmb: c(0.56, 0.46, 0.52), groundAmb: c(0.36, 0.26, 0.22),
            fog: c(0.98, 0.70, 0.50), fogDensity: 0.0050,
            water: c(0.46, 0.40, 0.42), waterDeep: c(0.18, 0.15, 0.24), clouds: 0.9
        ),
        Palette(
            "Misty Dawn",
            horizon: c(0.82, 0.87, 0.83), zenith: c(0.58, 0.70, 0.77),
            sunColor: c(0.92, 0.9, 0.84), sunDir: c(0.45, 0.62, -0.6),
            skyAmb: c(0.62, 0.66, 0.66), groundAmb: c(0.42, 0.45, 0.42),
            fog: c(0.83, 0.88, 0.85), fogDensity: 0.0085,
            water: c(0.40, 0.54, 0.52), waterDeep: c(0.20, 0.30, 0.32), clouds: 0.5
        ),
        Palette(
            "Snowy Peaks",
            horizon: c(0.86, 0.92, 0.98), zenith: c(0.40, 0.60, 0.90),
            sunColor: c(1.05, 1.03, 1.0), sunDir: c(0.35, 0.55, -0.7),
            skyAmb: c(0.62, 0.70, 0.82), groundAmb: c(0.58, 0.62, 0.68),
            fog: c(0.88, 0.92, 0.97), fogDensity: 0.0056,
            water: c(0.34, 0.56, 0.70), waterDeep: c(0.08, 0.22, 0.38), clouds: 0.6
        ),
        Palette(
            "Desert Oasis",
            horizon: c(1.0, 0.86, 0.62), zenith: c(0.30, 0.56, 0.92),
            sunColor: c(1.2, 1.05, 0.86), sunDir: c(-0.2, 0.8, -0.55),
            skyAmb: c(0.62, 0.58, 0.52), groundAmb: c(0.56, 0.43, 0.29),
            fog: c(0.98, 0.86, 0.66), fogDensity: 0.0048,
            water: c(0.16, 0.66, 0.62), waterDeep: c(0.03, 0.32, 0.36), clouds: 0.25
        ),
        Palette(
            "Lantern Night",
            horizon: c(0.20, 0.24, 0.46), zenith: c(0.03, 0.05, 0.15),
            sunColor: c(0.62, 0.68, 0.95), sunDir: c(0.4, 0.5, -0.75),
            skyAmb: c(0.30, 0.33, 0.52), groundAmb: c(0.16, 0.15, 0.22),
            fog: c(0.11, 0.14, 0.28), fogDensity: 0.006,
            water: c(0.08, 0.14, 0.28), waterDeep: c(0.02, 0.04, 0.11), clouds: 0.35
        ),
        Palette(
            "Candy Land",
            horizon: c(1.0, 0.83, 0.91), zenith: c(0.60, 0.68, 1.0),
            sunColor: c(1.12, 1.03, 1.03), sunDir: c(0.3, 0.75, -0.55),
            skyAmb: c(0.72, 0.63, 0.76), groundAmb: c(0.56, 0.46, 0.53),
            fog: c(1.0, 0.87, 0.94), fogDensity: 0.0045,
            water: c(0.92, 0.56, 0.74), waterDeep: c(0.60, 0.24, 0.46), clouds: 0.8
        ),
    ]
}
