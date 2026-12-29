import SwiftUI
import GameKit

// Android `ui/components/GameIcons.kt`: hand-drawn vector icons so the whole UI shares one chunky,
// rounded style. Coordinates are in the unit square of the icon's shorter side, like the Kotlin code.

enum IconKind: String, CaseIterable {
    case SETTINGS, MUSIC, SOUND, VIBRATE, LOCK, PLAY, PAUSE, BACK, STAR, COIN, AD, HOME, RETRY,
         LEFT, RIGHT, CHECK, GRID, CLOSE, SKIP, DOC, SHIELD, CROWN, BALL, SPEED, EYE, MAP, CHEST, GIFT, BELL, MAIL
}

/// `GameIcon(kind, modifier, tint, off)`. Pass `size` for Compose `Modifier.size(x.dp)`.
struct GameIcon: View {
    let kind: IconKind
    var size: CGFloat?
    var tint: Color = GameColors.Cream
    var off: Bool = false

    init(_ kind: IconKind, size: CGFloat? = nil, tint: Color = GameColors.Cream, off: Bool = false) {
        self.kind = kind
        self.size = size
        self.tint = tint
        self.off = off
    }

    var body: some View {
        let k = kind, t = tint, o = off
        Canvas { ctx, sz in
            drawGameIcon(ctx, sz, k, t)
            if o {
                let w = min(sz.width, sz.height)
                ctx.stroke(line(CGPoint(x: w * 0.12, y: w * 0.12), CGPoint(x: w * 0.88, y: w * 0.88)),
                           with: .color(GameColors.Coral), style: StrokeStyle(lineWidth: w * 0.11, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Path helpers (Compose DrawScope equivalents)

func line(_ a: CGPoint, _ b: CGPoint) -> Path {
    var p = Path()
    p.move(to: a)
    p.addLine(to: b)
    return p
}

func polyline(_ pts: [CGPoint]) -> Path {
    var p = Path()
    guard let f = pts.first else { return p }
    p.move(to: f)
    for q in pts.dropFirst() { p.addLine(to: q) }
    return p
}

/// Compose `drawArc(startAngle, sweepAngle, useCenter, topLeft, size)`: degrees, 0 = 3 o'clock,
/// positive sweep runs clockwise on screen.
func arcPath(_ rect: CGRect, start: Double, sweep: Double, useCenter: Bool = false) -> Path {
    var p = Path()
    let cx = rect.midX, cy = rect.midY, rx = rect.width / 2, ry = rect.height / 2
    let n = max(8, Int(abs(sweep) / 4))
    if useCenter { p.move(to: CGPoint(x: cx, y: cy)) }
    for i in 0...n {
        let a = (start + sweep * Double(i) / Double(n)) * .pi / 180
        let q = CGPoint(x: cx + rx * cos(a), y: cy + ry * sin(a))
        if i == 0 && !useCenter { p.move(to: q) } else { p.addLine(to: q) }
    }
    if useCenter { p.closeSubpath() }
    return p
}

func circlePath(_ c: CGPoint, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}

func roundRectPath(_ origin: CGPoint, _ size: CGSize, _ r: CGFloat) -> Path {
    Path(roundedRect: CGRect(origin: origin, size: size), cornerRadius: r, style: .circular)
}

/// `starPath(c, outer, inner)`: 5-point star, first point straight up.
func starPath(_ c: CGPoint, _ outer: CGFloat, _ inner: CGFloat) -> Path {
    var p = Path()
    for i in 0..<10 {
        let a = -Double.pi / 2 + Double(i) * Double.pi / 5
        let r = i % 2 == 0 ? outer : inner
        let o = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
        if i == 0 { p.move(to: o) } else { p.addLine(to: o) }
    }
    p.closeSubpath()
    return p
}

// MARK: - Icons

/// `DrawScope.drawGameIcon(kind, tint)`.
func drawGameIcon(_ ctx: GraphicsContext, _ size: CGSize, _ kind: IconKind, _ tint: Color) {
    let w = min(size.width, size.height)
    let ox = (size.width - w) / 2, oy = (size.height - w) / 2
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w + ox, y: y * w + oy) }
    func poly(_ pts: CGFloat...) -> Path {
        var path = Path()
        path.move(to: p(pts[0], pts[1]))
        var i = 2
        while i < pts.count { path.addLine(to: p(pts[i], pts[i + 1])); i += 2 }
        path.closeSubpath()
        return path
    }
    func sz(_ a: CGFloat, _ b: CGFloat) -> CGSize { CGSize(width: w * a, height: w * b) }
    func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
    let fill = GraphicsContext.Shading.color(tint)
    let shade = GraphicsContext.Shading.color(Color.black.opacity(0.28))

    switch kind {
    case .SETTINGS:
        var path = Path()
        let n = 8
        let c = p(0.5, 0.5)
        for i in 0..<(n * 4) {
            let a = (Double(i) / Double(n * 4)) * 2 * Double.pi - Double.pi / Double(n * 4)
            let r: CGFloat = i % 4 < 2 ? 0.46 : 0.33
            let o = CGPoint(x: c.x + CGFloat(cos(a)) * r * w, y: c.y + CGFloat(sin(a)) * r * w)
            if i == 0 { path.move(to: o) } else { path.addLine(to: o) }
        }
        path.closeSubpath()
        path.addPath(circlePath(c, w * 0.14))
        ctx.fill(path, with: fill, style: FillStyle(eoFill: true))
    case .MUSIC:
        ctx.fill(Path(ellipseIn: CGRect(origin: p(0.14, 0.62), size: sz(0.28, 0.22))), with: fill)
        ctx.fill(Path(ellipseIn: CGRect(origin: p(0.56, 0.54), size: sz(0.28, 0.22))), with: fill)
        ctx.stroke(line(p(0.39, 0.72), p(0.39, 0.2)), with: fill, style: StrokeStyle(lineWidth: w * 0.09, lineCap: .round))
        ctx.stroke(line(p(0.81, 0.64), p(0.81, 0.12)), with: fill, style: StrokeStyle(lineWidth: w * 0.09, lineCap: .round))
        ctx.fill(poly(0.35, 0.16, 0.85, 0.06, 0.85, 0.22, 0.35, 0.32), with: fill)
    case .SOUND:
        ctx.fill(poly(0.1, 0.37, 0.3, 0.37, 0.54, 0.16, 0.54, 0.84, 0.3, 0.63, 0.1, 0.63), with: fill)
        let st = StrokeStyle(lineWidth: w * 0.08, lineCap: .round)
        ctx.stroke(arcPath(CGRect(origin: p(0.42, 0.32), size: sz(0.36, 0.36)), start: -50, sweep: 100), with: fill, style: st)
        ctx.stroke(arcPath(CGRect(origin: p(0.36, 0.16), size: sz(0.64, 0.68)), start: -50, sweep: 100), with: fill, style: st)
    case .VIBRATE:
        ctx.stroke(roundRectPath(p(0.33, 0.14), sz(0.34, 0.72), w * 0.08), with: fill, lineWidth: w * 0.09)
        ctx.stroke(line(p(0.42, 0.74), p(0.58, 0.74)), with: fill, style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
        let z = round(w * 0.07)
        ctx.stroke(polyline([p(0.2, 0.28), p(0.1, 0.38), p(0.2, 0.5), p(0.1, 0.62), p(0.2, 0.72)]), with: fill, style: z)
        ctx.stroke(polyline([p(0.8, 0.28), p(0.9, 0.38), p(0.8, 0.5), p(0.9, 0.62), p(0.8, 0.72)]), with: fill, style: z)
    case .LOCK:
        ctx.stroke(arcPath(CGRect(origin: p(0.3, 0.14), size: sz(0.4, 0.44)), start: 180, sweep: 180), with: fill, lineWidth: w * 0.11)
        ctx.stroke(line(p(0.3, 0.36), p(0.3, 0.46)), with: fill, lineWidth: w * 0.11)
        ctx.stroke(line(p(0.7, 0.36), p(0.7, 0.46)), with: fill, lineWidth: w * 0.11)
        ctx.fill(roundRectPath(p(0.2, 0.42), sz(0.6, 0.46), w * 0.1), with: fill)
        ctx.fill(circlePath(p(0.5, 0.6), w * 0.07), with: shade)
        ctx.fill(roundRectPath(p(0.465, 0.6), sz(0.07, 0.16), w * 0.03), with: shade)
    case .PLAY:
        let tri = poly(0.3, 0.16, 0.86, 0.5, 0.3, 0.84)
        ctx.stroke(tri, with: fill, style: StrokeStyle(lineWidth: w * 0.1, lineJoin: .round))
        ctx.fill(tri, with: fill)
    case .PAUSE:
        ctx.fill(roundRectPath(p(0.22, 0.16), sz(0.2, 0.68), w * 0.07), with: fill)
        ctx.fill(roundRectPath(p(0.58, 0.16), sz(0.2, 0.68), w * 0.07), with: fill)
    case .BACK, .LEFT:
        ctx.stroke(polyline([p(0.64, 0.16), p(0.3, 0.5), p(0.64, 0.84)]), with: fill, style: round(w * 0.15))
    case .RIGHT:
        ctx.stroke(polyline([p(0.36, 0.16), p(0.7, 0.5), p(0.36, 0.84)]), with: fill, style: round(w * 0.15))
    case .STAR:
        ctx.fill(starPath(p(0.5, 0.53), w * 0.48, w * 0.21), with: fill)
    case .COIN:
        let c = p(0.5, 0.5)
        ctx.fill(circlePath(CGPoint(x: c.x, y: c.y + w * 0.03), w * 0.46), with: .color(GameColors.GoldDark))
        ctx.fill(circlePath(c, w * 0.44), with: .linearGradient(
            Gradient(colors: [Color(argb: 0xFFFFE680), GameColors.Gold]),
            startPoint: CGPoint(x: c.x, y: c.y - w * 0.46), endPoint: CGPoint(x: c.x, y: c.y + w * 0.46)))
        ctx.stroke(circlePath(c, w * 0.31), with: .color(GameColors.GoldDark.opacity(0.7)), lineWidth: w * 0.05)
        ctx.fill(starPath(CGPoint(x: c.x, y: c.y + w * 0.02), w * 0.2, w * 0.09), with: .color(Color(argb: 0xFFFFF4B0)))
    case .AD:
        ctx.fill(roundRectPath(p(0.08, 0.26), sz(0.6, 0.48), w * 0.1), with: fill)
        ctx.fill(poly(0.7, 0.42, 0.92, 0.28, 0.92, 0.72, 0.7, 0.58), with: fill)
        ctx.fill(poly(0.3, 0.38, 0.5, 0.5, 0.3, 0.62), with: shade)
    case .HOME:
        let house = poly(0.5, 0.12, 0.92, 0.5, 0.8, 0.5, 0.8, 0.88, 0.2, 0.88, 0.2, 0.5, 0.08, 0.5)
        ctx.stroke(house, with: fill, style: StrokeStyle(lineWidth: w * 0.06, lineJoin: .round))
        ctx.fill(house, with: fill)
        ctx.fill(roundRectPath(p(0.4, 0.6), sz(0.2, 0.28), w * 0.05), with: shade)
    case .RETRY:
        ctx.stroke(arcPath(CGRect(origin: p(0.18, 0.18), size: sz(0.64, 0.64)), start: -60, sweep: 290),
                   with: fill, style: StrokeStyle(lineWidth: w * 0.13, lineCap: .round))
        ctx.fill(poly(0.62, 0.04, 0.9, 0.24, 0.6, 0.38), with: fill)
    case .CHECK:
        ctx.stroke(polyline([p(0.18, 0.52), p(0.42, 0.76), p(0.84, 0.26)]), with: fill, style: round(w * 0.16))
    case .GRID:
        let s = sz(0.34, 0.34), r = w * 0.08
        ctx.fill(roundRectPath(p(0.12, 0.12), s, r), with: fill)
        ctx.fill(roundRectPath(p(0.54, 0.12), s, r), with: fill)
        ctx.fill(roundRectPath(p(0.12, 0.54), s, r), with: fill)
        ctx.fill(roundRectPath(p(0.54, 0.54), s, r), with: fill)
    case .CLOSE:
        ctx.stroke(line(p(0.22, 0.22), p(0.78, 0.78)), with: fill, style: StrokeStyle(lineWidth: w * 0.15, lineCap: .round))
        ctx.stroke(line(p(0.78, 0.22), p(0.22, 0.78)), with: fill, style: StrokeStyle(lineWidth: w * 0.15, lineCap: .round))
    case .SKIP:
        ctx.fill(poly(0.1, 0.2, 0.5, 0.5, 0.1, 0.8), with: fill)
        ctx.fill(poly(0.48, 0.2, 0.88, 0.5, 0.48, 0.8), with: fill)
    case .DOC:
        ctx.fill(poly(0.2, 0.08, 0.62, 0.08, 0.82, 0.28, 0.82, 0.92, 0.2, 0.92), with: fill)
        for y: CGFloat in [0.42, 0.56, 0.7] {
            ctx.stroke(line(p(0.32, y), p(0.7, y)), with: shade, style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
        }
    case .SHIELD:
        var path = Path()
        path.move(to: p(0.5, 0.06))
        path.addLine(to: p(0.86, 0.2))
        path.addQuadCurve(to: p(0.5, 0.94), control: p(0.86, 0.62))
        path.addQuadCurve(to: p(0.14, 0.2), control: p(0.14, 0.62))
        path.closeSubpath()
        ctx.fill(path, with: fill)
        ctx.stroke(polyline([p(0.34, 0.5), p(0.46, 0.62), p(0.68, 0.38)]), with: shade, style: round(w * 0.08))
    case .CHEST:
        // wooden chest with gold bands; full colour, tint ignored
        let wood = GraphicsContext.Shading.color(Color(argb: 0xFFB0702E))
        let woodDark = GraphicsContext.Shading.color(Color(argb: 0xFF6E3F17))
        let gold = GraphicsContext.Shading.color(GameColors.Gold)
        ctx.fill(roundRectPath(p(0.08, 0.2), sz(0.84, 0.32), w * 0.14), with: woodDark)
        ctx.fill(roundRectPath(p(0.1, 0.22), sz(0.8, 0.28), w * 0.12), with: wood)
        ctx.fill(roundRectPath(p(0.1, 0.48), sz(0.8, 0.38), w * 0.05), with: wood)
        ctx.fill(Path(CGRect(origin: p(0.1, 0.46), size: sz(0.8, 0.06))), with: woodDark)
        ctx.fill(Path(CGRect(origin: p(0.22, 0.22), size: sz(0.08, 0.64))), with: gold)
        ctx.fill(Path(CGRect(origin: p(0.7, 0.22), size: sz(0.08, 0.64))), with: gold)
        ctx.fill(roundRectPath(p(0.42, 0.42), sz(0.16, 0.2), w * 0.04), with: gold)
        ctx.fill(circlePath(p(0.5, 0.52), w * 0.03), with: woodDark)
    case .GIFT:
        ctx.fill(roundRectPath(p(0.14, 0.42), sz(0.72, 0.46), w * 0.06), with: fill)
        ctx.fill(roundRectPath(p(0.08, 0.3), sz(0.84, 0.16), w * 0.05), with: fill)
        ctx.fill(Path(CGRect(origin: p(0.45, 0.3), size: sz(0.1, 0.58))), with: shade)
        ctx.stroke(Path(ellipseIn: CGRect(origin: p(0.24, 0.12), size: sz(0.26, 0.2))), with: fill, lineWidth: w * 0.07)
        ctx.stroke(Path(ellipseIn: CGRect(origin: p(0.5, 0.12), size: sz(0.26, 0.2))), with: fill, lineWidth: w * 0.07)
    case .CROWN:
        ctx.fill(poly(0.1, 0.3, 0.32, 0.52, 0.5, 0.2, 0.68, 0.52, 0.9, 0.3, 0.8, 0.8, 0.2, 0.8), with: fill)
    case .BALL:
        ctx.fill(circlePath(p(0.5, 0.5), w * 0.42), with: fill)
        ctx.stroke(arcPath(CGRect(origin: p(0.2, 0.1), size: sz(0.5, 0.8)), start: -70, sweep: 140), with: shade, lineWidth: w * 0.07)
        ctx.stroke(arcPath(CGRect(origin: p(0.3, 0.1), size: sz(0.5, 0.8)), start: 110, sweep: 140), with: shade, lineWidth: w * 0.07)
    case .SPEED:
        ctx.stroke(arcPath(CGRect(origin: p(0.1, 0.14), size: sz(0.8, 0.8)), start: 150, sweep: 240),
                   with: fill, style: StrokeStyle(lineWidth: w * 0.1, lineCap: .round))
        ctx.stroke(line(p(0.5, 0.54), p(0.72, 0.32)), with: fill, style: StrokeStyle(lineWidth: w * 0.1, lineCap: .round))
        ctx.fill(circlePath(p(0.5, 0.54), w * 0.08), with: fill)
    case .MAP:
        var path = Path()
        path.move(to: p(0.2, 0.88))
        path.addQuadCurve(to: p(0.5, 0.5), control: p(0.95, 0.78))
        path.addQuadCurve(to: p(0.8, 0.12), control: p(0.05, 0.22))
        ctx.stroke(path, with: .color(tint.opacity(0.55)), style: StrokeStyle(lineWidth: w * 0.12, lineCap: .round))
        ctx.fill(circlePath(p(0.2, 0.88), w * 0.11), with: fill)
        ctx.fill(circlePath(p(0.5, 0.5), w * 0.11), with: fill)
        ctx.fill(circlePath(p(0.8, 0.12), w * 0.11), with: fill)
    case .EYE:
        ctx.stroke(Path(ellipseIn: CGRect(origin: p(0.06, 0.26), size: sz(0.88, 0.48))), with: fill, lineWidth: w * 0.08)
        ctx.fill(circlePath(p(0.5, 0.5), w * 0.15), with: fill)
    case .BELL:
        // Android 1.1 Notifications tile: domed bell, flared rim, clapper and knob
        var path = Path()
        path.move(to: p(0.5, 0.14))
        path.addCurve(to: p(0.26, 0.5), control1: p(0.34, 0.14), control2: p(0.26, 0.28))
        path.addLine(to: p(0.26, 0.62))
        path.addQuadCurve(to: p(0.12, 0.76), control: p(0.2, 0.72))
        path.addLine(to: p(0.88, 0.76))
        path.addQuadCurve(to: p(0.74, 0.62), control: p(0.8, 0.72))
        path.addLine(to: p(0.74, 0.5))
        path.addCurve(to: p(0.5, 0.14), control1: p(0.74, 0.28), control2: p(0.66, 0.14))
        path.closeSubpath()
        ctx.fill(path, with: fill)
        ctx.fill(circlePath(p(0.5, 0.1), w * 0.07), with: fill)
        ctx.fill(circlePath(p(0.5, 0.84), w * 0.09), with: fill)
        ctx.stroke(line(p(0.36, 0.34), p(0.33, 0.52)), with: .color(Color.white.opacity(0.45)), style: round(w * 0.06))
    case .MAIL:
        // Android 1.1 "Contact us": envelope with its flap
        ctx.fill(roundRectPath(p(0.1, 0.22), sz(0.8, 0.56), w * 0.08), with: fill)
        ctx.stroke(polyline([p(0.14, 0.28), p(0.5, 0.56), p(0.86, 0.28)]), with: shade, style: round(w * 0.07))
    }
}
