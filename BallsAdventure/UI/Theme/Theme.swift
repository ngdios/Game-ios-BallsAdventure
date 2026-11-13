import SwiftUI
import GameKit

// Android `ui/theme/Theme.kt`: colours, the Lilita One game font and the type scale.

enum GameColors {
    static let Cream = Color(argb: 0xFFFFF6DC)
    static let Ink = Color(argb: 0xFF3B230F)
    static let WoodLight = Color(argb: 0xFFD9A867)
    static let Wood = Color(argb: 0xFFB07A3E)
    static let WoodDark = Color(argb: 0xFF6E4520)
    static let Moss = Color(argb: 0xFF6DB33F)
    static let MossDark = Color(argb: 0xFF3E7A24)
    static let Leaf = Color(argb: 0xFF9BE05A)
    static let Sun = Color(argb: 0xFFFFD54A)
    static let Gold = Color(argb: 0xFFFFC21F)
    static let GoldDark = Color(argb: 0xFFC98A00)
    static let Lagoon = Color(argb: 0xFF2E9C8C)
    static let LagoonDeep = Color(argb: 0xFF155C55)
    static let Night = Color(argb: 0xFF0E3B38)
    static let Sky = Color(argb: 0xFF8FD3F0)
    static let SkyPale = Color(argb: 0xFFFFF4C2)
    static let Coral = Color(argb: 0xFFF0623E)
    static let CoralDark = Color(argb: 0xFFB13A1E)
    static let Ocean = Color(argb: 0xFF2F8FE0)
    static let OceanDark = Color(argb: 0xFF1B5BA6)
    static let Locked = Color(argb: 0xFF7D8C88)
    static let PanelTop = Color(argb: 0xFF3E8C6E)
    static let PanelBottom = Color(argb: 0xFF2A6650)
}

/// `GameFont` (res/font/lilita_one.ttf). PostScript name of Lilita One.
let GameFontName = "LilitaOne"

extension Font {
    /// Lilita One at a fixed size (Compose sp → pt; the game UI does not follow Dynamic Type).
    static func game(_ size: CGFloat) -> Font { .custom(GameFontName, fixedSize: size) }
}

/// `GameTypography` sizes (Material3 slots used by the screens).
enum GameTypography {
    static let displayLarge: CGFloat = 44
    static let headlineMedium: CGFloat = 28
    static let titleLarge: CGFloat = 22
    static let titleMedium: CGFloat = 18
    static let bodyLarge: CGFloat = 16
    static let bodyMedium: CGFloat = 14
    static let labelLarge: CGFloat = 16
}

/// One Android pixel on the reference phone (320 dpi, density 2) in points. Compose drawing code
/// that uses raw pixel constants (stroke widths, small offsets, graphicsLayer translations) is
/// converted with this so the look matches the reference screenshots.
let PX: CGFloat = 0.5

extension Color {
    /// Compose `color.copy(alpha = a)`.
    func alpha(_ a: Double) -> Color { opacity(a) }

    /// RGBA components in sRGB (0...1).
    var rgba: (r: Double, g: Double, b: Double, a: Double) {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
    }

    /// Compose `color.copy(red = red * k, green = green * k, blue = blue * k)`.
    func scaled(_ k: Double) -> Color {
        let c = rgba
        return Color(.sRGB, red: c.r * k, green: c.g * k, blue: c.b * k, opacity: c.a)
    }

    /// Compose `lerp(a, b, t)`.
    static func lerp(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let x = a.rgba, y = b.rgba
        return Color(.sRGB, red: x.r + (y.r - x.r) * t, green: x.g + (y.g - x.g) * t,
                     blue: x.b + (y.b - x.b) * t, opacity: x.a + (y.a - x.a) * t)
    }

    /// Compose `Color(r, g, b)` from 0...1 floats (clamped like Compose).
    init(r: Float, g: Float, b: Float) {
        self.init(.sRGB, red: Double(min(max(r, 0), 1)), green: Double(min(max(g, 0), 1)),
                  blue: Double(min(max(b, 0), 1)), opacity: 1)
    }
}

extension Spring {
    /// Compose `spring(dampingRatio, stiffness)` for keyframe animations.
    static func compose(dampingRatio: Double = 1, stiffness: Double = 1500) -> Spring {
        Spring(mass: 1, stiffness: stiffness, damping: 2 * dampingRatio * stiffness.squareRoot())
    }
}

extension Animation {
    /// Compose `tween(ms)` with the default FastOutSlowInEasing.
    static func tween(_ ms: Double) -> Animation { .timingCurve(0.4, 0, 0.2, 1, duration: ms / 1000) }
    /// Compose `tween(ms, easing = LinearEasing)`.
    static func linearTween(_ ms: Double) -> Animation { .linear(duration: ms / 1000) }
    /// Compose `spring()` defaults used by AnimatedVisibility fades/slides (StiffnessMediumLow).
    static var composeDefault: Animation { .compose(dampingRatio: 1, stiffness: 400) }
}

/// Compose stiffness constants.
enum Stiffness {
    static let High: Double = 10_000
    static let Medium: Double = 1500
    static let MediumLow: Double = 400
    static let Low: Double = 200
    static let VeryLow: Double = 50
}
