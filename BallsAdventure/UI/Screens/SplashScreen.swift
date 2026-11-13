import SwiftUI
import GameKit

/// Android `SplashScreen`: the logo letters drop in, a ball rolls along a plank and the loading bar
/// fills while the textures are generated and the first level is built behind the splash.
struct SplashScreen: View {
    let onDone: () -> Void
    @Environment(AppGraph.self) private var g
    @State private var anims: [CGFloat] = [0, 0, 0, 0, 0]
    @State private var sub: CGFloat = 0
    @State private var load: CGFloat = 0
    private let letters = Array("BALLS")

    init(onDone: @escaping () -> Void) { self.onDone = onDone }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(argb: 0xFF2D7F78), Color(argb: 0xFF1C5F5A), Color(argb: 0xFF123F3C)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            SplashRays().ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<letters.count, id: \.self) { i in
                        let v = anims[i]
                        GameText(String(letters[i]), size: 64, color: GameColors.Sun, outline: GameColors.WoodDark)
                            .rotationEffect(.degrees(Double((1 - v) * (i % 2 == 0 ? -25 : 25))))
                            .offset(y: (1 - v) * -400 * PX)
                            .opacity(Double(min(max(v, 0), 1)))
                    }
                }
                GameText("ADVENTURE", size: 34, color: .white, outline: GameColors.LagoonDeep)
                    .offset(y: -12)
                    .scaleEffect(sub)
                    .opacity(Double(min(max(sub, 0), 1)))
            }
            .offset(y: -60)
            // ball rolling along a plank
            RollingBall()
                .frame(maxWidth: .infinity)
                .frame(height: 70)
                .padding(.bottom, 140)
                .frame(maxHeight: .infinity, alignment: .bottom)
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7, style: .circular).fill(Color.black.opacity(0.35))
                    RoundedRectangle(cornerRadius: 7, style: .circular)
                        .fill(LinearGradient(colors: [GameColors.Leaf, GameColors.Sun], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 220 * load)
                }
                .frame(width: 220, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .circular))
                Spacer().frame(height: 10)
                GameText("Filling the lagoon…", size: 16, color: Color(argb: 0xFFCFEBDC))
            }
            .padding(.bottom, 70)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .task { await run() }
    }

    private func run() async {
        for i in 0..<letters.count {
            let delay = 0.12 + Double(i) * 0.09
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.compose(dampingRatio: 0.42, stiffness: 260)) { anims[i] = 1 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            withAnimation(.compose(dampingRatio: 0.6, stiffness: 200)) { sub = 1 }
        }
        let prep = Task.detached(priority: .userInitiated) { await TextureCache.warmUpAsync() }
        withAnimation(.tween(1500)) { load = 0.85 }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await prep.value
        withAnimation(.tween(250)) { load = 1 }
        try? await Task.sleep(nanoseconds: 250_000_000)
        // make sure the first level is ready behind the splash
        while g.controller.hud.loading && g.controller.hud.level != 0 {
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
        try? await Task.sleep(nanoseconds: 150_000_000)
        onDone()
    }
}

/// 14 slowly turning light rays and a warm glow behind the logo.
private struct SplashRays: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: Motion.reduce)) { tl in
            let rays = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 30) / 30 * 360
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height * 0.38)
                var path = Path()
                for i in 0..<14 {
                    let a = (rays + Double(i) * (360.0 / 14)) * Double.pi / 180
                    path.move(to: c)
                    path.addLine(to: CGPoint(x: c.x + CGFloat(cos(a - 0.09)) * size.height, y: c.y + CGFloat(sin(a - 0.09)) * size.height))
                    path.addLine(to: CGPoint(x: c.x + CGFloat(cos(a + 0.09)) * size.height, y: c.y + CGFloat(sin(a + 0.09)) * size.height))
                    path.closeSubpath()
                }
                ctx.fill(path, with: .color(Color.white.opacity(0.05)))
                let r = size.width * 0.6
                ctx.fill(circlePath(c, r), with: .radialGradient(Gradient(colors: [Color(argb: 0x55FFF1A0), .clear]),
                                                                center: c, startRadius: 0, endRadius: r))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Ball 1 rolling back and forth on a wooden plank (2.6 s loop).
private struct RollingBall: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let roll = CGFloat(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 7, style: .circular)
                    .fill(LinearGradient(colors: [GameColors.WoodLight, GameColors.Wood], startPoint: .top, endPoint: .bottom))
                    .fillMaxWidth(0.78)
                    .frame(height: 14)
                BallThumb(1)
                    .frame(width: 48, height: 48)
                    .rotationEffect(.degrees(Double(roll * 720)))
                    .offset(x: (roll * 2 - 1) * 130, y: -12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
