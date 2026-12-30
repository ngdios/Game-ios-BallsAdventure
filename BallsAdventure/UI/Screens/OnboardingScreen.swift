import SwiftUI
import GameKit

/// Android `OnboardingScreen`: 4 pages in a HorizontalPager with parallax, page dots, Skip and Next.
private struct Page {
    let title: String
    let body: String
}

private let pages: [Page] = [
    Page(title: "TAP TO ROLL", body: "Tap once and the ball rolls by itself. Drag left/right to steer, pull down to roll back, swipe up to jump."),
    Page(title: "DODGE & JUMP", body: "Swinging mallets, gaps and moving planks stand in your way. Stay on the track!"),
    Page(title: "GRAB THE COINS", body: "Collect coins on the way to earn up to three stars on every level."),
    Page(title: "UNLOCK NEW BALLS", body: "From beach balls to lava cores — unlock new balls and 3000 levels to master."),
]

/// Compose pager scroll/snap animations use spring(stiffness = StiffnessMediumLow).
private let pagerSpring = Animation.compose(dampingRatio: 1, stiffness: Stiffness.MediumLow)

struct OnboardingScreen: View {
    let onDone: () -> Void
    @Environment(AppGraph.self) private var g
    /// Continuous pager position in pages (Compose currentPage + currentPageOffsetFraction).
    @State private var pos: CGFloat = 0
    @State private var dragStart: CGFloat?

    init(onDone: @escaping () -> Void) { self.onDone = onDone }

    private var currentPage: Int { min(max(Int(pos.rounded()), 0), pages.count - 1) }

    var body: some View {
        ZStack {
            LagoonBackground()
            Color(argb: 0x33062420).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Spacer()
                    if currentPage < pages.count - 1 {
                        Pressable(label: "Skip", action: { g.click(); onDone() }) { _ in
                            GameText("SKIP", size: 18)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 18, style: .circular).fill(Color(argb: 0x66062420)))
                        }
                    } else {
                        Spacer().frame(height: 40)
                    }
                }
                .frame(minHeight: 40)
                .padding(16)
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack {
                        ForEach(0..<pages.count, id: \.self) { i in
                            PageContent(index: i)
                                .frame(width: w, height: geo.size.height)
                                .modifier(PagerPageTransform(pos: pos, index: i, pageWidth: w))
                        }
                    }
                    .frame(width: w, height: geo.size.height, alignment: .topLeading)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { v in
                                if dragStart == nil { dragStart = pos }
                                let raw = (dragStart ?? 0) - v.translation.width / max(1, w)
                                pos = min(max(raw, 0), CGFloat(pages.count - 1))
                            }
                            .onEnded { v in
                                let start = dragStart ?? pos
                                dragStart = nil
                                let predicted = start - v.predictedEndTranslation.width / max(1, w)
                                var target = predicted.rounded()
                                target = min(max(target, start.rounded() - 1), start.rounded() + 1)
                                target = min(max(target, 0), CGFloat(pages.count - 1))
                                withAnimation(pagerSpring) { pos = target }
                            }
                    )
                }
                HStack(spacing: 0) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        let on = i == currentPage
                        Capsule()
                            .fill(on ? GameColors.Sun : Color.white.opacity(0.5))
                            .frame(width: on ? 30 : 12, height: 12)
                            .animation(.compose(dampingRatio: 0.6, stiffness: Stiffness.Medium), value: on)
                            .padding(.horizontal, 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                let last = currentPage == pages.count - 1
                WoodButton(last ? "LET'S ROLL!" : "NEXT", {
                    if last { onDone() } else { withAnimation(pagerSpring) { pos = CGFloat(currentPage + 1) } }
                }, color: last ? .GREEN : .BLUE, icon: last ? .PLAY : nil, height: 66, textSize: 26)
                .fillMaxWidth()
                .padding(.horizontal, 32)
                .padding(.bottom, 30)
            }
        }
        // Android 1.1: the one automatic notification permission prompt (Onboarding or Home)
        .onAppear { g.promptNotificationsOnce() }
    }
}

/// Per-page parallax: the illustration lags behind the page, shrinks and fades with its distance.
private struct PagerPageTransform: ViewModifier, Animatable {
    var pos: CGFloat
    let index: Int
    let pageWidth: CGFloat

    var animatableData: CGFloat {
        get { pos }
        set { pos = newValue }
    }

    func body(content: Content) -> some View {
        content
            .environment(\.pageOffset, pos - CGFloat(index))
            .offset(x: (CGFloat(index) - pos) * pageWidth)
    }
}

private struct PageOffsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private extension EnvironmentValues {
    var pageOffset: CGFloat {
        get { self[PageOffsetKey.self] }
        set { self[PageOffsetKey.self] = newValue }
    }
}

private struct PageContent: View {
    let index: Int
    @Environment(\.pageOffset) private var offset

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // pages fully off screen don't run their looping animations
                if abs(offset) < 1 {
                    switch index {
                    case 0: SteerIllustration()
                    case 1: DodgeIllustration()
                    case 2: CoinIllustration()
                    default: BallsIllustration()
                    }
                }
            }
            .frame(width: 300, height: 300)
            .background(Color(argb: 0x55062420))
            .clipShape(RoundedRectangle(cornerRadius: 40, style: .circular))
            .scaleEffect(1 - abs(offset) * 0.25)
            .offset(x: offset * 300 * 0.35)
            .opacity(Double(1 - min(abs(offset), 1) * 0.6))
            Spacer().frame(height: 30)
            GameText(pages[index].title, size: 34, color: GameColors.Sun, outline: GameColors.WoodDark)
            Spacer().frame(height: 10)
            GameText(pages[index].body, size: 19, color: .white, maxLines: 4)
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Illustrations

/// `rememberT(ms)`: 0 → 1 linear loop.
private func loopT(_ date: Date, _ ms: Double) -> CGFloat {
    CGFloat(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: ms / 1000) / (ms / 1000))
}

/// Perspective plank track.
private func drawTrack(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
    let top = h * 0.12, bot = h * 1.0
    var path = Path()
    path.move(to: CGPoint(x: w * 0.42, y: top))
    path.addLine(to: CGPoint(x: w * 0.58, y: top))
    path.addLine(to: CGPoint(x: w * 0.86, y: bot))
    path.addLine(to: CGPoint(x: w * 0.14, y: bot))
    path.closeSubpath()
    ctx.fill(path, with: .linearGradient(Gradient(colors: [Color(argb: 0xFFB9AE8A), Color(argb: 0xFFE8DDBF)]),
                                         startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bot)))
    var y = top
    var step = h * 0.03
    while y < bot {
        let k = (y - top) / (bot - top)
        let l = w * (0.42 - 0.28 * k), r = w * (0.58 + 0.28 * k)
        ctx.stroke(line(CGPoint(x: l, y: y), CGPoint(x: r, y: y)), with: .color(Color(argb: 0xFF6B5A3C)), lineWidth: (1.5 + 3 * k) * PX)
        y += step
        step *= 1.12
    }
    ctx.stroke(line(CGPoint(x: w * 0.42, y: top), CGPoint(x: w * 0.14, y: bot)), with: .color(Color(argb: 0x8863A33A)), lineWidth: 8 * PX)
    ctx.stroke(line(CGPoint(x: w * 0.58, y: top), CGPoint(x: w * 0.86, y: bot)), with: .color(Color(argb: 0x8863A33A)), lineWidth: 8 * PX)
}

private struct SteerIllustration: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = loopT(tl.date, 2200)
            let x = sin(t * 6.2832)
            ZStack(alignment: .bottom) {
                Canvas { ctx, size in drawTrack(ctx, size.width, size.height) }
                BallThumb(0)
                    .frame(width: 70, height: 70)
                    .rotationEffect(.degrees(Double(x * 120)))
                    .offset(x: x * 60, y: -70)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let r = min(size.width, size.height) * 0.32
                    ctx.fill(circlePath(c, r), with: .color(Color.white.opacity(0.9)))
                    ctx.stroke(circlePath(c, r), with: .color(GameColors.Ocean), lineWidth: 5 * PX)
                }
                .frame(width: 48, height: 48)
                .offset(x: x * 90, y: -10)
            }
        }
    }
}

private struct DodgeIllustration: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = loopT(tl.date, 1800)
            let ang = sin(t * 6.2832) * 50
            let bx: CGFloat = sin(t * 6.2832) > 0 ? -1 : 1
            ZStack(alignment: .bottom) {
                Canvas { ctx, size in
                    _ = ang
                    drawTrack(ctx, size.width, size.height)
                    let w = size.width, h = size.height
                    let post = GraphicsContext.Shading.color(Color(argb: 0xFF6E4520))
                    ctx.fill(Path(CGRect(x: w * 0.2, y: h * 0.18, width: w * 0.6, height: 14 * PX)), with: post)
                    ctx.fill(Path(CGRect(x: w * 0.2, y: h * 0.18, width: 12 * PX, height: h * 0.5)), with: post)
                    ctx.fill(Path(CGRect(x: w * 0.8 - 12 * PX, y: h * 0.18, width: 12 * PX, height: h * 0.5)), with: post)
                    let pivot = CGPoint(x: w * 0.5, y: h * 0.2)
                    var m = ctx
                    m.translateBy(x: pivot.x, y: pivot.y)
                    m.rotate(by: .degrees(Double(ang)))
                    m.translateBy(x: -pivot.x, y: -pivot.y)
                    m.stroke(line(pivot, CGPoint(x: pivot.x, y: pivot.y + h * 0.36)), with: .color(Color(argb: 0xFF8B5A2B)), lineWidth: 10 * PX)
                    m.fill(roundRectPath(CGPoint(x: pivot.x - w * 0.14, y: pivot.y + h * 0.32), CGSize(width: w * 0.28, height: h * 0.13), 24 * PX),
                           with: .linearGradient(Gradient(colors: [Color(argb: 0xFFC08A55), Color(argb: 0xFF7A4E26)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                    m.fill(Path(CGRect(x: pivot.x - w * 0.09, y: pivot.y + h * 0.32, width: 8 * PX, height: h * 0.13)), with: .color(Color(argb: 0xFFCCC9B8)))
                    m.fill(Path(CGRect(x: pivot.x + w * 0.08, y: pivot.y + h * 0.32, width: 8 * PX, height: h * 0.13)), with: .color(Color(argb: 0xFFCCC9B8)))
                }
                BallThumb(2)
                    .frame(width: 64, height: 64)
                    .offset(x: bx * 50, y: -40)
            }
        }
    }
}

private struct CoinIllustration: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = loopT(tl.date, 1400)
            ZStack {
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in
                        let k = cos((t + CGFloat(i) * 0.2) * 6.2832)
                        GameIcon(.COIN)
                            .frame(width: 64, height: 64)
                            .scaleEffect(x: max(abs(k), 0.15), y: 1)
                            .offset(y: sin((t + CGFloat(i) * 0.33) * 6.2832) * 16 * PX)
                    }
                }
                .offset(y: -40)
                HStack(alignment: .top, spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        let pop = min(max(t * 3 - CGFloat(i), 0), 1)
                        GameIcon(.STAR, tint: pop > 0.5 ? GameColors.Sun : Color(argb: 0x66FFFFFF))
                            .frame(width: i == 1 ? 62 : 50, height: i == 1 ? 62 : 50)
                            .scaleEffect(0.6 + 0.4 * pop)
                    }
                }
                .padding(.bottom, 40)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

private struct BallsIllustration: View {
    private let ids = [4, 5, 11, 12, 14]
    var body: some View {
        TimelineView(.animation) { tl in
            let t = loopT(tl.date, 3000)
            ZStack {
                ForEach(0..<ids.count, id: \.self) { k in
                    let a = (t + CGFloat(k) / CGFloat(ids.count)) * 6.2832
                    let depth = (cos(a) + 1) / 2
                    let d = 50 + 46 * depth
                    BallThumb(ids[k])
                        .frame(width: d, height: d)
                        .rotationEffect(.degrees(Double(t * 360)))
                        .opacity(Double(0.45 + 0.55 * depth))
                        .offset(x: sin(a) * 95, y: (1 - depth) * -30)
                }
            }
        }
    }
}
