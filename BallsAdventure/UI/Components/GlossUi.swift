import SwiftUI
import GameKit

// Android 1.1 restyled its menus: glossy teal panels with a gold title pill, glossy toggle tiles,
// buttons and white sparkles. These controls copy that look (colours sampled from 1.1 on a phone).
// The Settings screen uses them. Every other screen keeps the 1.0 wooden controls in Components.swift.

enum GlossColors {
    static let panelTop = Color(argb: 0xFF4C959C)
    static let panelMid = Color(argb: 0xFF27727E)
    static let panelBottom = Color(argb: 0xFF114655)
    static let panelRim = Color(argb: 0xFF062C36)
    static let panelEdge = Color(argb: 0xFFA4C4C9)
    static let titleTop = Color(argb: 0xFFFFEFA5)
    static let titleMid = Color(argb: 0xFFFEDB53)
    static let titleBottom = Color(argb: 0xFFF9C84C)
    static let titleRim = Color(argb: 0xFF824E00)
    static let rowTop = Color(argb: 0xFF5BA8AC)
    static let rowMid = Color(argb: 0xFF307D87)
    static let rowBottom = Color(argb: 0xFF1D5663)
    static let rowRim = Color(argb: 0xFF194852)
    static let rowEdge = Color(argb: 0xFF9BC0C5)
    static let tan = Color(argb: 0xFFDBAD72)
    static let tanLight = Color(argb: 0xFFF5E7D4)
    static let tanDark = Color(argb: 0xFFCC9F68)
    static let tanRim = Color(argb: 0xFF4D2F15)
    static let greenTop = Color(argb: 0xFFC3F397)
    static let greenMid = Color(argb: 0xFF82D047)
    static let greenBottom = Color(argb: 0xFF6FBF3E)
    static let greenRim = Color(argb: 0xFF204D0F)
    static let greenLip = Color(argb: 0xFF2F6A18)
    static let offTop = Color(argb: 0xFF9DB5B2)
    static let offBottom = Color(argb: 0xFF5F7C79)
    static let offRim = Color(argb: 0xFF2E4644)
    static let track = Color(argb: 0xFF1B4D53)
    static let mint = Color(argb: 0xFFCFEBDC)
}

/// White four-point twinkle drawn on 1.1 panels, tiles and buttons.
struct Sparkle: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rx = r.width / 2, ry = r.height / 2
        let k: CGFloat = 0.16
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - ry))
        p.addQuadCurve(to: CGPoint(x: c.x + rx, y: c.y), control: CGPoint(x: c.x + rx * k, y: c.y - ry * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + ry), control: CGPoint(x: c.x + rx * k, y: c.y + ry * k))
        p.addQuadCurve(to: CGPoint(x: c.x - rx, y: c.y), control: CGPoint(x: c.x - rx * k, y: c.y + ry * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - ry), control: CGPoint(x: c.x - rx * k, y: c.y - ry * k))
        p.closeSubpath()
        return p
    }
}

private struct SparkleDot: View {
    var size: CGFloat
    var body: some View {
        Sparkle().fill(Color.white.opacity(0.95))
            .frame(width: size, height: size)
            .shadow(color: .white.opacity(0.6), radius: size * 0.2)
            .allowsHitTesting(false)
    }
}

// MARK: - Panel

/// Android 1.1 panel: teal glass with a dark rim, a light inner edge, sparkles and a gold title pill
/// centred on its top edge.
struct GlossPanel<Content: View>: View {
    var title: String?
    let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .circular)
        ZStack(alignment: .top) {
            VStack(spacing: 0) { content }
                .padding(.horizontal, 20)
                .padding(.top, title != nil ? 38 : 22)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
                .background(
                    ZStack {
                        LinearGradient(stops: [.init(color: GlossColors.panelTop, location: 0),
                                               .init(color: GlossColors.panelMid, location: 0.55),
                                               .init(color: GlossColors.panelBottom, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                        // soft diagonal sheen across the glass
                        LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.2),
                                               .init(color: .white.opacity(0.07), location: 0.35),
                                               .init(color: .white.opacity(0), location: 0.5)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    .clipShape(shape)
                    .overlay(shape.inset(by: 2).strokeBorder(GlossColors.panelEdge, lineWidth: 1.5))
                    .overlay(shape.strokeBorder(GlossColors.panelRim, lineWidth: 2))
                    .overlay(alignment: .topLeading) { SparkleDot(size: 16).padding(.leading, 9).padding(.top, title != nil ? 16 : 10) }
                    .overlay(alignment: .bottomTrailing) { SparkleDot(size: 12).padding(10) }
                    .background(shape.fill(GlossColors.panelBottom).elevation(16))
                )
                .padding(.top, title != nil ? 26 : 0)
            if let title {
                GlossTitle(title: title)
            }
        }
    }
}

/// Gold pill title of a 1.1 panel.
struct GlossTitle: View {
    let title: String
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        GameText(title, size: 29, outline: GlossColors.titleRim, maxLines: 1)
            .padding(.horizontal, 30)
            .frame(minWidth: 200)
            .frame(height: 52)
            .background(
                ZStack {
                    LinearGradient(stops: [.init(color: GlossColors.titleTop, location: 0),
                                           .init(color: GlossColors.titleMid, location: 0.5),
                                           .init(color: GlossColors.titleBottom, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                    GeometryReader { geo in
                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.1)],
                                                      startPoint: .top, endPoint: .bottom))
                            .frame(width: geo.size.width - 20, height: geo.size.height * 0.36)
                            .offset(x: 10, y: 4)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(GlossColors.titleRim, lineWidth: 2))
                .overlay(alignment: .topTrailing) { SparkleDot(size: 14).padding(.trailing, 10).padding(.top, 5) }
                .background(shape.fill(GlossColors.titleRim).offset(y: 3).elevation(8))
            )
    }
}

// MARK: - Toggle tile

/// Android 1.1 glossy square toggle with its label under it. Green while on, grey with a slash while off.
struct GlossToggleTile: View {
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
            let shape = RoundedRectangle(cornerRadius: 18, style: .circular)
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(colors: [GlossColors.offTop, GlossColors.offBottom], startPoint: .top, endPoint: .bottom)
                    LinearGradient(stops: [.init(color: GlossColors.greenTop, location: 0),
                                           .init(color: GlossColors.greenMid, location: 0.6),
                                           .init(color: GlossColors.greenBottom, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .opacity(isOn ? 1 : 0)
                        .animation(.tween(200), value: isOn)
                    // glossy top half
                    RoundedRectangle(cornerRadius: 14, style: .circular)
                        .fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 54, height: 26)
                        .offset(y: -15)
                    GameIcon(ic, size: 36, tint: GameColors.Cream, off: !isOn)
                }
                .frame(width: 66, height: 66)
                .clipShape(shape)
                .overlay(shape.strokeBorder(isOn ? GlossColors.greenRim : GlossColors.offRim, lineWidth: 2))
                .overlay(alignment: .topTrailing) { SparkleDot(size: 13).padding(.trailing, 6).padding(.top, 6) }
                .background(shape.fill(isOn ? GlossColors.greenLip : GlossColors.offRim).offset(y: 4).elevation(6))
                Spacer().frame(height: 10)
                GameText(lb, size: 16, maxLines: 1)
                    .fixedSize()
            }
            .scaleEffect(pressed ? 0.9 : 1)
            .animation(.compose(dampingRatio: 0.45, stiffness: Stiffness.Medium), value: pressed)
        }
        .accessibilityValue(on ? "On" : "Off")
    }
}

// MARK: - Slider

/// Android 1.1 slider: dark teal groove, glossy green fill, gold ball thumb with a sparkle. `value` in 0...1.
struct GlossSlider: View {
    let value: Float
    let onChange: (Float) -> Void

    init(_ value: Float, _ onChange: @escaping (Float) -> Void) {
        self.value = value
        self.onChange = onChange
    }

    var body: some View {
        let r: CGFloat = 14
        let v = CGFloat(min(max(value, 0), 1))
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { ctx, size in
                let trackH: CGFloat = 12
                let y = size.height / 2
                let w = size.width
                let groove = roundRectPath(CGPoint(x: r, y: y - trackH / 2), CGSize(width: w - 2 * r, height: trackH), trackH / 2)
                ctx.fill(groove, with: .color(GlossColors.track))
                ctx.stroke(groove, with: .color(Color.black.opacity(0.25)), lineWidth: 1)
                let x = r + (w - 2 * r) * v
                if x - r > 0 {
                    let fill = roundRectPath(CGPoint(x: r, y: y - trackH / 2), CGSize(width: x - r, height: trackH), trackH / 2)
                    ctx.fill(fill, with: .linearGradient(
                        Gradient(stops: [.init(color: Color(argb: 0xFFBCE19D), location: 0),
                                         .init(color: Color(argb: 0xFF66A63B), location: 0.5),
                                         .init(color: Color(argb: 0xFF478429), location: 1)]),
                        startPoint: CGPoint(x: 0, y: y - trackH / 2), endPoint: CGPoint(x: 0, y: y + trackH / 2)))
                }
                ctx.fill(circlePath(CGPoint(x: x, y: y + 3 * PX), r), with: .color(Color.black.opacity(0.3)))
                ctx.fill(circlePath(CGPoint(x: x, y: y), r), with: .radialGradient(
                    Gradient(colors: [Color(argb: 0xFFFFF2B0), GameColors.Gold]),
                    center: CGPoint(x: x - r * 0.3, y: y - r * 0.3), startRadius: 0, endRadius: r * 1.3))
                ctx.stroke(circlePath(CGPoint(x: x, y: y), r), with: .color(GameColors.GoldDark), lineWidth: 2.5 * PX)
                let sp = Sparkle().path(in: CGRect(x: x + r * 0.05, y: y - r * 0.75, width: r * 0.6, height: r * 0.6))
                ctx.fill(sp, with: .color(.white.opacity(0.95)))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                let f = (e.location.x - r) / max(1, width - 2 * r)
                onChange(Float(min(max(f, 0), 1)))
            })
        }
        .frame(height: 38)
    }
}

// MARK: - Segmented

/// Android 1.1 segmented picker: dark teal tray, the chosen option a glossy green pill.
struct GlossSegmented: View {
    let options: [String]
    let selected: Int
    let onSelect: (Int) -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let tray = RoundedRectangle(cornerRadius: 16, style: .circular)
        HStack(spacing: 4) {
            ForEach(0..<options.count, id: \.self) { i in
                let on = i == selected
                let shape = RoundedRectangle(cornerRadius: 12, style: .circular)
                Pressable(label: options[i], action: { g.click(); onSelect(i) }) { _ in
                    GameText(options[i], size: 17, color: on ? GameColors.Cream : GlossColors.mint,
                             outline: on ? GlossColors.greenRim : GameColors.Ink, maxLines: 1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if on {
                                ZStack {
                                    LinearGradient(stops: [.init(color: Color(argb: 0xFFB0EA7E), location: 0),
                                                           .init(color: Color(argb: 0xFF87D54B), location: 0.5),
                                                           .init(color: GlossColors.greenBottom, location: 1)],
                                                   startPoint: .top, endPoint: .bottom)
                                    VStack(spacing: 0) {
                                        RoundedRectangle(cornerRadius: 9, style: .circular)
                                            .fill(Color.white.opacity(0.3))
                                            .frame(height: 13)
                                            .padding(.horizontal, 6)
                                            .padding(.top, 3)
                                        Spacer(minLength: 0)
                                    }
                                }
                                .clipShape(shape)
                                .overlay(shape.strokeBorder(GlossColors.greenRim, lineWidth: 2))
                            }
                        }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: 50)
        .background(
            tray.fill(LinearGradient(colors: [Color(argb: 0xFF1D4A55), Color(argb: 0xFF25545F)], startPoint: .top, endPoint: .bottom))
                .overlay(tray.inset(by: 1.5).strokeBorder(GlossColors.panelEdge.opacity(0.55), lineWidth: 1.5))
                .overlay(tray.strokeBorder(GlossColors.panelRim, lineWidth: 1.5))
        )
    }
}

// MARK: - Link row

/// Android 1.1 menu row: teal glass bar, tan icon box, label and chevron.
struct GlossLinkRow: View {
    let icon: IconKind
    let label: String
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .circular)
        let box = RoundedRectangle(cornerRadius: 9, style: .circular)
        Pressable(label: label, action: { g.click(); onClick() }) { pressed in
            HStack(spacing: 0) {
                ZStack {
                    LinearGradient(stops: [.init(color: GlossColors.tanLight, location: 0),
                                           .init(color: GlossColors.tan, location: 0.35),
                                           .init(color: GlossColors.tanDark, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                    GameIcon(icon, size: 22, tint: GameColors.Cream)
                        .shadow(color: GlossColors.tanRim.opacity(0.55), radius: 0, x: 0, y: 1)
                }
                .frame(width: 36, height: 36)
                .clipShape(box)
                .overlay(box.strokeBorder(GlossColors.tanRim, lineWidth: 2))
                Spacer().frame(width: 14)
                GameText(label, size: 20, align: .leading, maxLines: 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                GameIcon(.RIGHT, size: 18, tint: GlossColors.mint)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(stops: [.init(color: GlossColors.rowTop, location: 0),
                                       .init(color: GlossColors.rowMid, location: 0.5),
                                       .init(color: GlossColors.rowBottom, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .clipShape(shape)
                    .overlay(shape.inset(by: 2).strokeBorder(GlossColors.rowEdge.opacity(0.9), lineWidth: 1))
                    .overlay(shape.strokeBorder(GlossColors.rowRim, lineWidth: 2))
                    .background(shape.fill(GlossColors.rowRim).offset(y: 3).elevation(6))
            )
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(.compose(dampingRatio: 0.5, stiffness: 700), value: pressed)
        }
    }
}

// MARK: - Button

/// Android 1.1 glossy button: the 1.0 button colours without the wood grain, a dark outline,
/// a lip that sinks on press and a sparkle. Width comes from the caller (`fillMaxWidth`).
struct GlossButton: View {
    let text: String
    let onClick: () -> Void
    var color: ButtonColor = .GREEN
    var icon: IconKind?
    var height: CGFloat = 50
    var textSize: CGFloat = 20
    @Environment(AppGraph.self) private var g

    init(_ text: String, _ onClick: @escaping () -> Void, color: ButtonColor = .GREEN, icon: IconKind? = nil,
         height: CGFloat = 50, textSize: CGFloat = 20) {
        self.text = text
        self.onClick = onClick
        self.color = color
        self.icon = icon
        self.height = height
        self.textSize = textSize
    }

    var body: some View {
        let c = color, h = height, ic = icon, t = text, ts = textSize
        Pressable(label: text, action: { g.click(); onClick() }) { pressed in
            let lip: CGFloat = pressed ? 1 : 5
            let shape = RoundedRectangle(cornerRadius: h * 0.4, style: .circular)
            ZStack(alignment: .top) {
                shape.fill(c.lip)
                    .overlay(shape.strokeBorder(Color.black.opacity(0.35), lineWidth: 2))
                    .frame(height: h)
                    .elevation(6)
                    .offset(y: 5)
                ZStack {
                    LinearGradient(colors: [c.top, c.bottom], startPoint: .top, endPoint: .bottom)
                    VStack(spacing: 0) {
                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                                      startPoint: .top, endPoint: .bottom))
                            .frame(height: h * 0.38)
                            .padding(.horizontal, h * 0.3)
                            .padding(.top, 3)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 0) {
                        if let ic {
                            GameIcon(ic, size: h * 0.42, tint: GameColors.Cream)
                            Spacer().frame(width: 10)
                        }
                        GameText(t, size: ts, outline: c.lip, maxLines: 1)
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: h)
                .clipShape(shape)
                .overlay(shape.strokeBorder(c.lip, lineWidth: 2))
                .overlay(alignment: .topTrailing) { SparkleDot(size: 13).padding(.trailing, h * 0.35).padding(.top, 5) }
                .offset(y: 5 - lip)
                .animation(.compose(dampingRatio: 1, stiffness: 900), value: pressed)
            }
            .frame(maxWidth: .infinity)
            .frame(height: h + 5, alignment: .top)
            .scaleEffect(pressed ? 0.95 : 1)
            .animation(.compose(dampingRatio: 0.45, stiffness: 700), value: pressed)
        }
    }
}
