import SwiftUI
import GameKit

// Android `ui/components/Components.kt`: chunky outlined text, wooden buttons, panels, counters,
// star row, dialogs, the painted lagoon backdrop, toggles and sliders.

// MARK: - Click feedback

extension AppGraph {
    /// `rememberClick()`: click feedback used by every button.
    func click() { sound.click(); haptics.tick() }

    /// `AppGraph.playUnlock()`.
    func playUnlock() { sound.play(.UNLOCK); haptics.click() }
}

/// Compose `clickable(interactionSource, indication = null)` + `collectIsPressedAsState()`:
/// a plain button whose look is drawn from the pressed state.
struct Pressable<Content: View>: View {
    var enabled: Bool = true
    var label: String = ""
    let action: () -> Void
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(PressedStateStyle(content: content))
            .disabled(!enabled)
            .accessibilityLabel(label)
    }
}

private struct PressedStateStyle<Content: View>: ButtonStyle {
    let content: (Bool) -> Content
    func makeBody(configuration: Configuration) -> some View {
        content(configuration.isPressed).contentShape(Rectangle())
    }
}

// MARK: - Layout helpers

/// Compose `Modifier.fillMaxWidth(fraction)`.
struct FractionWidthLayout: Layout {
    let fraction: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let base = proposal.width ?? s.sizeThatFits(.unspecified).width
        let w = base * fraction
        let h = s.sizeThatFits(ProposedViewSize(width: w, height: proposal.height)).height
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

extension View {
    /// Compose `Modifier.fillMaxWidth()` / `fillMaxWidth(fraction)`.
    @ViewBuilder
    func fillMaxWidth(_ fraction: CGFloat = 1) -> some View {
        if fraction >= 1 {
            frame(maxWidth: .infinity)
        } else {
            FractionWidthLayout(fraction: fraction) { self }
        }
    }

    /// Compose `Modifier.shadow(elevation, shape)` (soft Material shadow).
    func elevation(_ dp: CGFloat) -> some View {
        shadow(color: .black.opacity(0.24), radius: dp * 0.5, x: 0, y: dp * 0.35)
    }
}

// MARK: - GameText

/// Chunky outlined game text: a round-joined stroke of `outlineWidth` (default 0.28 × size) with a
/// hard drop shadow, and the fill on top (Compose stroked TextStyle + Shadow).
struct GameText: View {
    let text: String
    var size: CGFloat = 20
    var color: Color = GameColors.Cream
    var outline: Color = GameColors.Ink
    var outlineWidth: CGFloat = 0
    var align: TextAlignment = .center
    var shadow: Bool = true
    var maxLines: Int = 2

    init(_ text: String, size: CGFloat = 20, color: Color = GameColors.Cream, outline: Color = GameColors.Ink,
         outlineWidth: CGFloat = 0, align: TextAlignment = .center, shadow: Bool = true, maxLines: Int = 2) {
        self.text = text
        self.size = size
        self.color = color
        self.outline = outline
        self.outlineWidth = outlineWidth
        self.align = align
        self.shadow = shadow
        self.maxLines = maxLines
    }

    var body: some View {
        let ow = outlineWidth > 0 ? outlineWidth : size * 0.28
        // Compose strokes the glyph outline centred on the edge: half the width shows outside.
        let r = ow / 2
        let n = r < 2.5 ? 8 : (r < 6 ? 12 : 16)
        let base = Text(verbatim: text).font(.game(size))
        ZStack {
            ZStack {
                ForEach(0..<n, id: \.self) { i in
                    let a = Double(i) / Double(n) * 2 * Double.pi
                    base.foregroundStyle(outline)
                        .offset(x: CGFloat(cos(a)) * r, y: CGFloat(sin(a)) * r)
                }
                base.foregroundStyle(outline)
            }
            .compositingGroup()
            .shadow(color: shadow ? Color.black.opacity(0.35) : .clear, radius: 0, x: 0, y: ow * 0.7)
            base.foregroundStyle(color)
        }
        .lineLimit(maxLines)
        .multilineTextAlignment(align)
        .minimumScaleFactor(maxLines == 1 ? 0.5 : 0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// `animateIntAsState` + GameText: the number eases between values when wrapped in an animation.
struct AnimatedGameNumber: View, Animatable {
    var value: Double
    var size: CGFloat
    var color: Color = GameColors.Cream
    var prefix: String = ""
    var suffix: String = ""

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        GameText("\(prefix)\(Int(value))\(suffix)", size: size, color: color, maxLines: 1)
    }
}

// MARK: - Buttons

enum ButtonColor: CaseIterable {
    case GREEN, GOLD, BLUE, RED, WOOD, GRAY, PURPLE

    var top: Color {
        switch self {
        case .GREEN: return Color(argb: 0xFF8EDB4E)
        case .GOLD: return Color(argb: 0xFFFFDD55)
        case .BLUE: return Color(argb: 0xFF5FC2FF)
        case .RED: return Color(argb: 0xFFFF8A63)
        case .WOOD: return Color(argb: 0xFFE2B57A)
        case .GRAY: return Color(argb: 0xFFB9C4C1)
        case .PURPLE: return Color(argb: 0xFFC08BFF)
        }
    }

    var bottom: Color {
        switch self {
        case .GREEN: return Color(argb: 0xFF4E9F2C)
        case .GOLD: return Color(argb: 0xFFF2A516)
        case .BLUE: return Color(argb: 0xFF2A84DC)
        case .RED: return Color(argb: 0xFFE2472A)
        case .WOOD: return Color(argb: 0xFFA9733A)
        case .GRAY: return Color(argb: 0xFF7F8C89)
        case .PURPLE: return Color(argb: 0xFF7D45D6)
        }
    }

    var lip: Color {
        switch self {
        case .GREEN: return Color(argb: 0xFF2F6A18)
        case .GOLD: return Color(argb: 0xFFB06C00)
        case .BLUE: return Color(argb: 0xFF16508F)
        case .RED: return Color(argb: 0xFF962710)
        case .WOOD: return Color(argb: 0xFF6B4320)
        case .GRAY: return Color(argb: 0xFF515B59)
        case .PURPLE: return Color(argb: 0xFF4A2290)
        }
    }

    var rim: Color {
        switch self {
        case .GREEN: return Color(argb: 0xFFC6F59A)
        case .GOLD: return Color(argb: 0xFFFFF0A8)
        case .BLUE: return Color(argb: 0xFFB6E6FF)
        case .RED: return Color(argb: 0xFFFFC2AE)
        case .WOOD: return Color(argb: 0xFFF6D9A8)
        case .GRAY: return Color(argb: 0xFFDDE5E3)
        case .PURPLE: return Color(argb: 0xFFE2CCFF)
        }
    }
}

/// Big wooden button with a lip that sinks on press. Width comes from the caller (`fillMaxWidth`).
struct WoodButton: View {
    let text: String
    let onClick: () -> Void
    var color: ButtonColor = .GREEN
    var icon: IconKind?
    var height: CGFloat = 62
    var textSize: CGFloat = 24
    var enabled: Bool = true
    var corner: CGFloat = 20
    @Environment(AppGraph.self) private var g

    init(_ text: String, _ onClick: @escaping () -> Void, color: ButtonColor = .GREEN, icon: IconKind? = nil,
         height: CGFloat = 62, textSize: CGFloat = 24, enabled: Bool = true, corner: CGFloat = 20) {
        self.text = text
        self.onClick = onClick
        self.color = color
        self.icon = icon
        self.height = height
        self.textSize = textSize
        self.enabled = enabled
        self.corner = corner
    }

    var body: some View {
        let c = enabled ? color : .GRAY
        let h = height, cr = corner, ic = icon, t = text, ts = textSize
        Pressable(enabled: enabled, label: text, action: { g.click(); onClick() }) { pressed in
            let lip: CGFloat = pressed ? 1 : 5
            let shape = RoundedRectangle(cornerRadius: cr, style: .circular)
            ZStack(alignment: .top) {
                shape.fill(c.lip)
                    .frame(height: h)
                    .elevation(6)
                    .offset(y: 5)
                ZStack {
                    WoodButtonFace(c: c)
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(c.rim.opacity(0.8), lineWidth: 2.5))
                    HStack(spacing: 0) {
                        if let ic {
                            GameIcon(ic, size: h * 0.42, tint: GameColors.Cream)
                            if !t.isEmpty { Spacer().frame(width: 10) }
                        }
                        if !t.isEmpty { GameText(t, size: ts, outline: c.lip, maxLines: 1) }
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: h)
                .offset(y: 5 - lip)
                .animation(.compose(dampingRatio: 1, stiffness: 900), value: pressed)
            }
            .frame(maxWidth: .infinity)
            .frame(height: h + 5, alignment: .top)
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(.compose(dampingRatio: 0.45, stiffness: 700), value: pressed)
        }
    }
}

/// Face of a WoodButton: gradient, glossy highlight and a little wood grain.
private struct WoodButtonFace: View {
    let c: ButtonColor
    var body: some View {
        let top = c.top, bottom = c.bottom
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            ctx.fill(roundRectPath(CGPoint(x: w * 0.04, y: h * 0.07), CGSize(width: w * 0.92, height: h * 0.42), h * 0.3),
                     with: .linearGradient(Gradient(colors: [Color.white.opacity(0.45), .clear]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.55)))
            for i in 0..<4 {
                let y = h * (0.58 + CGFloat(i) * 0.1)
                ctx.stroke(line(CGPoint(x: w * 0.1, y: y), CGPoint(x: w * (0.5 + 0.1 * CGFloat(i)), y: y + PX)),
                           with: .color(Color.black.opacity(0.06)), lineWidth: 2 * PX)
            }
        }
    }
}

/// Round wooden icon button.
struct RoundButton: View {
    let icon: IconKind
    let onClick: () -> Void
    var size: CGFloat = 54
    var color: ButtonColor = .WOOD
    var off: Bool = false
    @Environment(AppGraph.self) private var g

    init(_ icon: IconKind, _ onClick: @escaping () -> Void, size: CGFloat = 54, color: ButtonColor = .WOOD, off: Bool = false) {
        self.icon = icon
        self.onClick = onClick
        self.size = size
        self.color = color
        self.off = off
    }

    var body: some View {
        let s = size, c = color, ic = icon, o = off
        Pressable(label: icon.rawValue.lowercased(), action: { g.click(); onClick() }) { pressed in
            ZStack(alignment: .topLeading) {
                Circle().fill(c.lip)
                    .frame(width: s, height: s)
                    .elevation(5)
                    .offset(y: 4)
                ZStack {
                    Canvas { ctx, sz in
                        let w = sz.width, h = sz.height
                        ctx.fill(Path(ellipseIn: CGRect(origin: .zero, size: sz)), with: .linearGradient(
                            Gradient(colors: [c.top, c.bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                        ctx.fill(Path(ellipseIn: CGRect(x: w * 0.18, y: h * 0.06, width: w * 0.64, height: h * 0.4)),
                                 with: .linearGradient(Gradient(colors: [Color.white.opacity(0.5), .clear]),
                                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.5)))
                    }
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(c.rim.opacity(0.85), lineWidth: 2.5))
                    GameIcon(ic, size: s * 0.5, tint: GameColors.Cream, off: o)
                }
                .frame(width: s, height: s)
            }
            .frame(width: s + 4, height: s + 4, alignment: .topLeading)
            .scaleEffect(pressed ? 0.88 : 1)
            .animation(.compose(dampingRatio: 0.4, stiffness: 800), value: pressed)
        }
    }
}

// MARK: - Panels

/// Mossy wooden board used for dialogs and settings.
struct WoodPanel<Content: View>: View {
    var title: String?
    let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .circular)
        ZStack(alignment: .top) {
            VStack(spacing: 0) { content }
                .padding(.leading, 20)
                .padding(.trailing, 20)
                .padding(.top, title != nil ? 38 : 22)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
                .background(
                    PanelPlanks()
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(Color(argb: 0xFF9FD8B5).opacity(0.55), lineWidth: 3))
                        .background(shape.fill(GameColors.PanelBottom).elevation(16))
                )
                .padding(.top, title != nil ? 26 : 0)
            if let title {
                PanelTitle(title: title)
            }
        }
    }
}

private struct PanelPlanks: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [GameColors.PanelTop, GameColors.PanelBottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            let plank: CGFloat = 46
            var y = plank
            while y < h {
                ctx.stroke(line(CGPoint(x: 0, y: y), CGPoint(x: w, y: y)), with: .color(Color.black.opacity(0.16)), lineWidth: 3 * PX)
                ctx.stroke(line(CGPoint(x: 0, y: y + 3 * PX), CGPoint(x: w, y: y + 3 * PX)), with: .color(Color.white.opacity(0.07)), lineWidth: 2 * PX)
                y += plank
            }
            for k in 0..<26 {
                let gy = CGFloat((k * 73) % 997) / 997 * h
                let gx = CGFloat((k * 151) % 991) / 991 * w
                ctx.stroke(line(CGPoint(x: gx, y: gy), CGPoint(x: gx + w * 0.35, y: gy + 2 * PX)),
                           with: .color(Color.white.opacity(0.05)), lineWidth: 2 * PX)
            }
            // nail heads in the corners
            let r: CGFloat = 4, m: CGFloat = 14
            for pt in [CGPoint(x: m, y: m), CGPoint(x: w - m, y: m), CGPoint(x: m, y: h - m), CGPoint(x: w - m, y: h - m)] {
                ctx.fill(circlePath(CGPoint(x: pt.x, y: pt.y + 1.5 * PX), r), with: .color(Color.black.opacity(0.25)))
                ctx.fill(circlePath(pt, r), with: .color(Color(argb: 0xFFC9D2CF)))
            }
        }
    }
}

private struct PanelTitle: View {
    let title: String
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        GameText(title, size: 28, outline: GameColors.WoodDark, maxLines: 1)
            .padding(.horizontal, 26)
            .frame(minWidth: 200)
            .frame(height: 54)
            .background(
                ZStack {
                    LinearGradient(colors: [GameColors.WoodLight, GameColors.Wood], startPoint: .top, endPoint: .bottom)
                    shape.strokeBorder(GameColors.WoodDark, lineWidth: 3)
                    Canvas { ctx, size in
                        let w = size.width, h = size.height
                        for i in 1...3 {
                            let y = h * CGFloat(i) / 4
                            ctx.stroke(line(CGPoint(x: 8 * PX, y: y), CGPoint(x: w - 8 * PX, y: y + 2 * PX)),
                                       with: .color(GameColors.WoodDark.opacity(0.18)), lineWidth: 2 * PX)
                        }
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                            Gradient(colors: [GameColors.Leaf.opacity(0.8), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.25)))
                    }
                }
                .clipShape(shape)
                .background(shape.fill(GameColors.Wood).elevation(8))
            )
    }
}

// MARK: - Counters

struct CoinCounter: View {
    let coins: Int
    var body: some View {
        Pill {
            GameIcon(.COIN, size: 28)
            Spacer().frame(width: 6)
            AnimatedGameNumber(value: Double(coins), size: 20)
                .animation(.tween(700), value: coins)
        }
    }
}

struct StarCounter: View {
    let stars: Int
    var body: some View {
        Pill {
            GameIcon(.STAR, size: 26, tint: GameColors.Sun)
            Spacer().frame(width: 6)
            GameText("\(stars)", size: 20, maxLines: 1)
        }
    }
}

struct Pill<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .circular)
        HStack(spacing: 0) { content }
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(height: 40)
            .background(shape.fill(Color.black.opacity(0.32)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 2))
            .clipShape(shape)
    }
}

// MARK: - Stars

/// Stars that pop in one after another.
struct StarRow: View {
    let stars: Int
    var size: CGFloat = 56
    var animate: Bool = true
    var onStar: (Int) -> Void = { _ in }

    @State private var anim: [CGFloat]

    init(_ stars: Int, size: CGFloat = 56, animate: Bool = true, onStar: @escaping (Int) -> Void = { _ in }) {
        self.stars = stars
        self.size = size
        self.animate = animate
        self.onStar = onStar
        _anim = State(initialValue: Array(repeating: animate ? 0 : 1, count: 3))
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<3, id: \.self) { i in
                let earned = i < stars
                let s: CGFloat = earned ? anim[i] : 1
                let d = i == 1 ? size * 1.2 : size
                ZStack {
                    GameIcon(.STAR, tint: Color.black.opacity(0.3)).offset(y: 3)
                    GameIcon(.STAR, tint: earned ? GameColors.Sun : Color(argb: 0xFF2B5E4E))
                    if earned { GameIcon(.STAR, tint: Color(argb: 0xFFFFF1A0)).padding(size * 0.22) }
                }
                .frame(width: d, height: d)
                .scaleEffect(s)
                .rotationEffect(.degrees(Double((1 - s) * 90)))
                .padding(.bottom, i == 1 ? 12 : 0)
            }
        }
        .task(id: stars) {
            guard animate else { anim = [1, 1, 1]; return }
            var waited: UInt64 = 0
            for i in 0..<3 {
                if i < stars {
                    let at = UInt64(250 + i * 320)
                    try? await Task.sleep(nanoseconds: (at - waited) * 1_000_000)
                    waited = at
                    if Task.isCancelled { return }
                    onStar(i)
                    withAnimation(.compose(dampingRatio: 0.38, stiffness: Stiffness.MediumLow)) { anim[i] = 1 }
                } else {
                    anim[i] = 1
                }
            }
        }
    }
}

// MARK: - Dialog

/// Full-screen dim + springy panel, drawn in-window over a blurred backdrop.
struct GameDialog<Content: View>: View {
    let visible: Bool
    var onDismiss: (() -> Void)?
    let content: Content

    init(_ visible: Bool, onDismiss: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.visible = visible
        self.onDismiss = onDismiss
        self.content = content()
    }

    var body: some View {
        ZStack {
            if visible {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color(argb: 0xAA06201E)
                }
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss?() }
                .transition(.asymmetric(insertion: AnyTransition.opacity.animation(.tween(180)),
                                        removal: AnyTransition.opacity.animation(.tween(160))))
                content
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .padding(.horizontal, 24)
                    .transition(.asymmetric(
                        insertion: AnyTransition.scale(scale: 0.7).combined(with: .opacity)
                            .animation(.compose(dampingRatio: 0.6, stiffness: 500)),
                        removal: AnyTransition.opacity.animation(.tween(160))))
            }
        }
    }
}

// MARK: - Lagoon backdrop

/// Painted lagoon backdrop for screens that do not show the 3D world. Shapes are cached; only the
/// rays and waves animate (paused under Reduce Motion).
struct LagoonBackground: View {
    @State private var shapes = LagoonShapes()

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: Motion.reduce)) { tl in
            let now = tl.date.timeIntervalSinceReferenceDate
            let t = CGFloat(now.truncatingRemainder(dividingBy: 9) / 9)
            let rays = CGFloat(now.truncatingRemainder(dividingBy: 60) / 60 * 360)
            let cache = shapes
            Canvas { ctx, size in
                cache.draw(ctx, size, t: t, rays: rays)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Cached geometry for `LagoonBackground` (Compose `drawWithCache`).
final class LagoonShapes {
    private var size: CGSize = .zero
    private var rayPath = Path()
    private var hills = Path()
    private var palms = Path()
    private let skyColors = [Color(argb: 0xFF7CC8EE), GameColors.SkyPale, Color(argb: 0xFFFFE9A0)]
    private let lagoonColors = [Color(argb: 0xFF9EDBC8), GameColors.Lagoon, GameColors.LagoonDeep]
    private let sunColors = [Color.white.opacity(0.9), Color(argb: 0x00FFF6C0)]

    private func build(_ s: CGSize) {
        size = s
        let w = s.width, h = s.height
        let horizon = h * 0.42
        let sun = CGPoint(x: w * 0.78, y: h * 0.13)
        var rp = Path()
        for i in 0..<12 {
            let a = CGFloat(i * 30) * .pi / 180
            rp.move(to: sun)
            rp.addLine(to: CGPoint(x: sun.x + cos(a - 0.08) * h, y: sun.y + sin(a - 0.08) * h))
            rp.addLine(to: CGPoint(x: sun.x + cos(a + 0.08) * h, y: sun.y + sin(a + 0.08) * h))
            rp.closeSubpath()
        }
        rayPath = rp
        var hp = Path()
        hp.move(to: CGPoint(x: 0, y: horizon))
        var x: CGFloat = 0
        while x <= w {
            hp.addLine(to: CGPoint(x: x, y: horizon - h * (0.04 + 0.035 * sin(x / w * 7) + 0.02 * sin(x / w * 17))))
            x += w / 40
        }
        hp.addLine(to: CGPoint(x: w, y: horizon))
        hp.closeSubpath()
        hills = hp
        var pp = Path()
        addPalm(&pp, CGPoint(x: -w * 0.02, y: h * 0.62), h * 0.42, 0.25)
        addPalm(&pp, CGPoint(x: w * 1.02, y: h * 0.7), h * 0.36, -0.3)
        palms = pp
    }

    func draw(_ ctx: GraphicsContext, _ s: CGSize, t: CGFloat, rays: CGFloat) {
        if s != size { build(s) }
        let w = s.width, h = s.height
        let horizon = h * 0.42
        let sun = CGPoint(x: w * 0.78, y: h * 0.13)
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)), with: .linearGradient(
            Gradient(colors: skyColors), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
        var rc = ctx
        rc.translateBy(x: sun.x, y: sun.y)
        rc.rotate(by: .degrees(Double(rays)))
        rc.translateBy(x: -sun.x, y: -sun.y)
        rc.fill(rayPath, with: .color(Color.white.opacity(0.07)))
        ctx.fill(circlePath(sun, w * 0.3), with: .radialGradient(Gradient(colors: sunColors), center: sun, startRadius: 0, endRadius: w * 0.3))
        ctx.fill(hills, with: .color(Color(argb: 0xFF6FA880)))
        ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)), with: .linearGradient(
            Gradient(colors: lagoonColors), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
        for i in 0..<14 {
            let y = horizon + (h - horizon) * ((CGFloat(i) + 0.5) / 14)
            let k = CGFloat(i + 1) / 14
            let ph = t * 2 * .pi + CGFloat(i)
            let x0 = w * (CGFloat(i) * 0.37).truncatingRemainder(dividingBy: 1) + sin(ph) * 30 * PX * k
            ctx.stroke(line(CGPoint(x: x0, y: y), CGPoint(x: x0 + w * 0.12 * (0.5 + k), y: y)),
                       with: .color(Color.white.opacity(Double(0.16 + 0.1 * k))), lineWidth: (2 + 3 * k) * PX)
            let x1 = (x0 + w * 0.5).truncatingRemainder(dividingBy: w)
            ctx.stroke(line(CGPoint(x: x1, y: y + 8 * PX), CGPoint(x: x1 + w * 0.08 * (0.5 + k), y: y + 8 * PX)),
                       with: .color(Color.white.opacity(0.10)), lineWidth: (2 + 2 * k) * PX)
        }
        ctx.fill(palms, with: .color(Color(argb: 0xFF1F4D3A).opacity(0.55)))
    }

    private func addPalm(_ path: inout Path, _ base: CGPoint, _ height: CGFloat, _ lean: CGFloat) {
        let top = CGPoint(x: base.x + lean * height, y: base.y - height)
        path.move(to: CGPoint(x: base.x - height * 0.03, y: base.y))
        path.addQuadCurve(to: top, control: CGPoint(x: base.x + lean * height * 0.2, y: base.y - height * 0.5))
        path.addLine(to: CGPoint(x: top.x + height * 0.025, y: top.y))
        path.addQuadCurve(to: CGPoint(x: base.x + height * 0.04, y: base.y),
                          control: CGPoint(x: base.x + lean * height * 0.2 + height * 0.05, y: base.y - height * 0.5))
        path.closeSubpath()
        for i in 0..<7 {
            let a = -CGFloat.pi * (0.05 + CGFloat(i) / 7 * 0.9)
            let len = height * 0.42
            let end = CGPoint(x: top.x + cos(a) * len, y: top.y + sin(a) * len * 0.5 + len * 0.35)
            let ctrl = CGPoint(x: top.x + cos(a) * len * 0.5, y: top.y + sin(a) * len * 0.6 - len * 0.05)
            path.move(to: top)
            path.addQuadCurve(to: end, control: CGPoint(x: ctrl.x, y: ctrl.y - len * 0.08))
            path.addQuadCurve(to: top, control: CGPoint(x: ctrl.x, y: ctrl.y + len * 0.08))
            path.closeSubpath()
        }
    }
}

// MARK: - Toggles and sliders

struct ToggleTile: View {
    let icon: IconKind
    let label: String
    let on: Bool
    let onToggle: () -> Void
    @Environment(AppGraph.self) private var g

    init(_ icon: IconKind, _ label: String, _ on: Bool, _ onToggle: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.on = on
        self.onToggle = onToggle
    }

    var body: some View {
        let isOn = on, ic = icon, lb = label
        Pressable(label: label, action: { g.click(); onToggle() }) { pressed in
            let shape = RoundedRectangle(cornerRadius: 20, style: .circular)
            let onBg = GameColors.Moss, offBg = Color(argb: 0xFF55716A)
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(colors: [Color.lerp(offBg, .white, 0.25), offBg], startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [Color.lerp(onBg, .white, 0.25), onBg], startPoint: .top, endPoint: .bottom)
                        .opacity(isOn ? 1 : 0)
                        .animation(.tween(200), value: isOn)
                    GameIcon(ic, size: 36, tint: GameColors.Cream, off: !isOn)
                }
                .frame(width: 66, height: 66)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 2.5))
                .background(shape.fill(offBg).elevation(6))
                Spacer().frame(height: 6)
                GameText(lb, size: 15, maxLines: 1)
            }
            .scaleEffect(pressed ? 0.9 : 1)
            .animation(.compose(dampingRatio: 0.45, stiffness: Stiffness.Medium), value: pressed)
        }
    }
}

/// Wooden slider with a ball-shaped thumb. `value` in 0...1.
struct GameSlider: View {
    let value: Float
    let onChange: (Float) -> Void

    init(_ value: Float, _ onChange: @escaping (Float) -> Void) {
        self.value = value
        self.onChange = onChange
    }

    var body: some View {
        let r: CGFloat = 13
        let v = CGFloat(min(max(value, 0), 1))
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { ctx, size in
                let trackH: CGFloat = 12
                let y = size.height / 2
                let w = size.width
                ctx.fill(roundRectPath(CGPoint(x: r, y: y - trackH / 2), CGSize(width: w - 2 * r, height: trackH), trackH / 2),
                         with: .color(Color.black.opacity(0.3)))
                let x = r + (w - 2 * r) * v
                if x - r > 0 {
                    ctx.fill(roundRectPath(CGPoint(x: r, y: y - trackH / 2), CGSize(width: x - r, height: trackH), trackH / 2),
                             with: .linearGradient(Gradient(colors: [GameColors.Moss, GameColors.Leaf]),
                                                   startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
                }
                ctx.fill(circlePath(CGPoint(x: x, y: y + 3 * PX), r), with: .color(Color.black.opacity(0.3)))
                ctx.fill(circlePath(CGPoint(x: x, y: y), r), with: .radialGradient(
                    Gradient(colors: [Color(argb: 0xFFFFF2B0), GameColors.Gold]),
                    center: CGPoint(x: x - r * 0.3, y: y - r * 0.3), startRadius: 0, endRadius: r * 1.3))
                ctx.stroke(circlePath(CGPoint(x: x, y: y), r), with: .color(GameColors.GoldDark), lineWidth: 2.5 * PX)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                let f = (e.location.x - r) / max(1, width - 2 * r)
                onChange(Float(min(max(f, 0), 1)))
            })
        }
        .frame(height: 36)
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        GameText(text, size: 17, color: Color(argb: 0xFFDFF5E6), align: .leading, maxLines: 1)
    }
}

// MARK: - Pulse

extension View {
    /// `rememberPulse(min, max, period)` applied as a scale (infinite FastOutSlowIn ping-pong).
    func pulseScale(_ min: Double = 0.96, _ max: Double = 1.04, period: Int = 1100, enabled: Bool = true) -> some View {
        modifier(PulseModifier(min: min, max: max, period: period, enabled: enabled, kind: .scale))
    }

    /// `rememberPulse(min, max, period)` applied as a vertical offset in points.
    func pulseOffsetY(_ min: Double, _ max: Double, period: Int) -> some View {
        modifier(PulseModifier(min: min, max: max, period: period, enabled: true, kind: .offsetY))
    }
}

private struct PulseModifier: ViewModifier {
    enum Kind { case scale, offsetY }
    let min: Double
    let max: Double
    let period: Int
    let enabled: Bool
    let kind: Kind

    func body(content: Content) -> some View {
        if enabled && !Motion.reduce {
            content.phaseAnimator([min, max]) { c, v in
                c.scaleEffect(kind == .scale ? v : 1).offset(y: kind == .offsetY ? v : 0)
            } animation: { _ in
                .timingCurve(0.4, 0, 0.2, 1, duration: Double(period) / 1000)
            }
        } else {
            content.scaleEffect(kind == .scale ? (min + max) / 2 : 1)
        }
    }
}

// MARK: - One-shot "snap then spring" scale (Animatable.snapTo + animateTo)

extension View {
    /// Each time `trigger` changes the view jumps to `from` and springs back to 1.
    func popScale(trigger: Int, from: CGFloat, spring: Spring) -> some View {
        keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { c, s in
            c.scaleEffect(s)
        } keyframes: { _ in
            MoveKeyframe(from)
            SpringKeyframe(CGFloat(1), spring: spring)
        }
    }
}
