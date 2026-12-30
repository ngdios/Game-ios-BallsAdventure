import SwiftUI
import GameKit

private struct WinInfo: Equatable {
    let level: Int
    let stars: Int
    let coins: Int
    let total: Int
}

/// Android `GameScreen`: steering surface over the 3D world, HUD, ready hint, toasts, confetti and the
/// pause / level complete / level failed dialogs.
struct GameScreen: View {
    let startLevel: Int
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var level: Int
    @State private var paused = false
    @State private var win: WinInfo?
    @State private var failed = false
    @State private var toast: String?
    @State private var toastId = 0
    @State private var confetti = 0

    init(_ startLevel: Int, _ nav: Navigator) {
        self.startLevel = startLevel
        self.nav = nav
        _level = State(initialValue: startLevel)
    }

    var body: some View {
        let ctl = g.controller
        let settings = g.settings.state
        ZStack {
            // touch surface for steering: drag left/right anywhere
            SteerSurface(input: ctl.world.input)

            // HUD
            HStack(spacing: 0) {
                RoundButton(.PAUSE, { if win == nil && !failed { paused = true } }, size: 48)
                Spacer().frame(width: 10)
                ProgressTrack(level: level).allowsHitTesting(false)
                Spacer().frame(width: 10)
                CoinHud().allowsHitTesting(false)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxHeight: .infinity, alignment: .top)

            ReadyHint(level: level, paused: paused)

            // toast
            ZStack {
                if let toast {
                    GameText(toast, size: 22, color: GameColors.Leaf)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 20, style: .circular).fill(Color(argb: 0xCC0E3B38)))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .circular).strokeBorder(GameColors.Leaf.opacity(0.6), lineWidth: 2))
                        .transition(AnyTransition.move(edge: .top).combined(with: .opacity).animation(.composeDefault))
                }
            }
            .padding(.top, 110)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)

            ConfettiOverlay(trigger: confetti)

            // pause
            GameDialog(paused, onDismiss: { paused = false }) {
                WoodPanel(title: "PAUSED") {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ToggleTile(.MUSIC, "Music", settings.musicOn) { g.updateSettings { $0.musicOn.toggle() } }
                        Spacer(minLength: 0)
                        ToggleTile(.SOUND, "Sound", settings.sfxOn) { g.updateSettings { $0.sfxOn.toggle() } }
                        Spacer(minLength: 0)
                        ToggleTile(.VIBRATE, "Haptics", settings.hapticsOn) { g.updateSettings { $0.hapticsOn.toggle() } }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer().frame(height: 20)
                    WoodButton("RESUME", { paused = false }, icon: .PLAY).fillMaxWidth()
                    Spacer().frame(height: 8)
                    HStack(spacing: 10) {
                        WoodButton("RESTART", { paused = false; ctl.startLevel(level) }, color: .GOLD, icon: .RETRY, height: 54, textSize: 18)
                        WoodButton("HOME", { goHome() }, color: .BLUE, icon: .HOME, height: 54, textSize: 18)
                    }
                }
                .fillMaxWidth()
            }

            // win
            GameDialog(win != nil) {
                if let w = win {
                    WinPanel(w: w, onNext: { level = w.level + 1 }, onReplay: { win = nil; ctl.startLevel(w.level) }, onHome: { goHome() })
                }
            }

            // fail
            GameDialog(failed) {
                FailPanel(
                    level: level,
                    onRetry: { failed = false; ctl.retry() },
                    onSkip: {
                        g.ads.show(.skipLevel, onReward: {
                            g.progress.skipLevel(level)
                            g.sound.play(.UNLOCK)
                            level += 1
                        })
                    },
                    onHome: { goHome() }
                )
            }
        }
        .onChange(of: level, initial: true) { _, l in
            win = nil; failed = false; paused = false
            ctl.startLevel(l)
            g.progress.setCurrentLevel(l)
        }
        .onAppear { g.music.play(.GAME) }
        .onChange(of: g.pauseSignal) { _, _ in
            if win == nil && !failed { paused = true }
        }
        .onChange(of: paused, initial: true) { _, p in
            if p { ctl.pause() } else if win == nil { ctl.resume() }
        }
        .task {
            for await e in ctl.events {
                await handle(e)
            }
        }
        .task(id: toastId) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if Task.isCancelled { return }
            withAnimation(.composeDefault) { toast = nil }
        }
    }

    private func handle(_ e: GameEvent) async {
        switch e {
        case let .Won(level, stars, coins, totalCoins):
            g.progress.completeLevel(level, stars, coins)
            confetti += 1
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            win = WinInfo(level: level, stars: stars, coins: coins, total: totalCoins)
        case .Failed:
            try? await Task.sleep(nanoseconds: 250_000_000)
            failed = true
        case .Respawned:
            withAnimation(.composeDefault) { toast = "Whoops! Try again"; toastId += 1 }
        case .Checkpoint:
            withAnimation(.composeDefault) { toast = "Checkpoint!"; toastId += 1 }
        case .Started:
            break
        }
    }

    private func goHome() {
        paused = false
        g.controller.abandon()
        nav.popToHome()
    }
}

// MARK: - Steering

/// Full-screen drag surface. Deltas go out in points; the renderer reports `screenW/H` in (render-scaled)
/// points, which keeps Android's touch-pixels ÷ surface-pixels steering ratio.
private struct SteerSurface: View {
    let input: GameInput
    @State private var lastX: CGFloat?
    @State private var lastY: CGFloat = 0
    @State private var startY: CGFloat = 0
    @GestureState private var touching = false

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { v in
                        let ms = v.time.timeIntervalSinceReferenceDate * 1000
                        if lastX == nil {
                            input.down(Float(v.startLocation.y), ms)
                            lastX = v.startLocation.x
                            lastY = v.startLocation.y
                            startY = v.startLocation.y
                        }
                        input.move(Float(v.location.x - (lastX ?? v.location.x)), Float(v.location.y - lastY),
                                   y: Float(v.location.y), ms: ms, dyFromStart: Float(v.location.y - startY))
                        lastX = v.location.x
                        lastY = v.location.y
                    }
            )
            .onChange(of: touching) { _, now in
                // ends and cancellations both reset the gesture state
                if !now && lastX != nil { lastX = nil; input.up() }
            }
            .ignoresSafeArea()
    }
}

// MARK: - HUD pieces (each reads the HUD itself so progress ticks only redraw them)

private struct ProgressTrack: View {
    let level: Int
    @Environment(AppGraph.self) private var g

    var body: some View {
        let progress = CGFloat(g.controller.hud.progress)
        HStack(spacing: 0) {
            LevelBubble(n: level, color: GameColors.Ocean)
            GeometryReader { geo in
                let w = geo.size.width * min(max(progress, 0.02), 1)
                let h = geo.size.height
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.35)
                    LinearGradient(colors: [GameColors.Leaf, GameColors.Sun], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width)
                        .mask(alignment: .leading) {
                            RoundedRectangle(cornerRadius: h / 2, style: .circular).frame(width: w)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .circular))
            }
            .frame(height: 16)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            LevelBubble(n: min(level + 1, LevelGenerator.MAX_LEVEL), color: Color(argb: 0xFF7A8C88))
        }
    }
}

private struct LevelBubble: View {
    let n: Int
    let color: Color
    var body: some View {
        ZStack {
            Circle().fill(color)
            Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 2.5)
            GameText("\(n)", size: n >= 1000 ? 11 : (n >= 100 ? 13 : 16), maxLines: 1)
        }
        .frame(width: 36, height: 36)
    }
}

private struct CoinHud: View {
    @Environment(AppGraph.self) private var g
    @State private var bump = 0

    var body: some View {
        let hud = g.controller.hud
        let coins = hud.coins
        HStack(spacing: 0) {
            GameIcon(.COIN, size: 28)
                .popScale(trigger: bump, from: 1.3, spring: .compose(dampingRatio: 0.4, stiffness: Stiffness.Medium))
            Spacer().frame(width: 6)
            GameText("\(coins)/\(hud.totalCoins)", size: 18, maxLines: 1)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 20, style: .circular).fill(Color.black.opacity(0.32)))
        .onChange(of: coins) { _, c in if c > 0 { bump += 1 } }
    }
}

/// "LEVEL n" + swipe hint while the level waits for the first touch.
private struct ReadyHint: View {
    let level: Int
    let paused: Bool
    @Environment(AppGraph.self) private var g

    var body: some View {
        let hud = g.controller.hud
        let ready = hud.state == .READY && !hud.loading
        ZStack {
            if ready && !paused {
                ZStack {
                    VStack(spacing: 0) {
                        GameText("LEVEL \(level)", size: 50, color: .white)
                        if level % 10 == 0 { GameText("CHALLENGE LEVEL", size: 18, color: GameColors.Sun) }
                    }
                    .padding(.top, 150)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    // Full-screen frame so the hint lines up with the 3D view, which also ignores the safe area.
                    GeometryReader { geo in
                        let place = GestureHint.placement(screenH: geo.size.height, safeBottom: geo.safeAreaInsets.bottom)
                        SwipeHint()
                            .scaleEffect(place.scale, anchor: .top)
                            .frame(width: geo.size.width, alignment: .top)
                            .offset(y: place.top)
                    }
                    .ignoresSafeArea()
                }
                .transition(.asymmetric(
                    insertion: AnyTransition.opacity.animation(.composeDefault)
                        .combined(with: AnyTransition.scale(scale: 0.6).animation(.compose(dampingRatio: 0.55, stiffness: Stiffness.Medium))),
                    removal: AnyTransition.opacity.animation(.tween(200))))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The gesture the ready-screen hint is teaching right now. 1.1 cycles them every 3 s.
enum GestureHint: Int, CaseIterable {
    case STEER, JUMP, BACK

    var caption: String {
        switch self {
        case .STEER: return "DRAG LEFT / RIGHT TO STEER"
        case .JUMP: return "SWIPE UP TO JUMP"
        case .BACK: return "PULL DOWN TO ROLL BACK"
        }
    }

    var next: GestureHint { GestureHint(rawValue: (rawValue + 1) % GestureHint.allCases.count)! }

    static let cycleSeconds: Double = 3.0

    /// The ball's lowest point on screen while the level waits, as a fraction of the full screen height.
    /// The camera's vertical field of view is fixed, so this is the same on every iPhone (measured 0.724).
    static let ballBottomFraction: CGFloat = 0.735
    /// Natural height of the hint: 100 motion area + pill + 6 gap + caption.
    static let naturalHeight: CGFloat = 178

    /// Where the hint goes so it never covers the ball: its top just below the ball, shrunk (not below
    /// 0.7) when the space down to the home indicator is shorter than the hint.
    static func placement(screenH: CGFloat, safeBottom: CGFloat) -> (top: CGFloat, scale: CGFloat) {
        let top = screenH * ballBottomFraction + 6
        let room = screenH - safeBottom - 8 - top
        return (top, min(1, max(0.7, room / naturalHeight)))
    }

    /// Offset (pt) and alpha of trail dot `index` (0 is the lead dot) at loop phase `t` in 0..<1.
    /// Jump: rises from +30 to -30 with an ease-out. Back: slides from -28 to +28 with a smoothstep.
    static func flickDot(jump: Bool, t: Double, index: Int) -> (y: Double, alpha: Double) {
        let p = t - 0.035 * Double(index)
        if p < 0 { return (0, 0) }
        func clamp01(_ v: Double) -> Double { min(max(v, 0), 1) }
        if jump {
            let q = 1 - clamp01((p - 0.12) / 0.22)
            let y = 30 - (1 - q * q) * 60
            let a = p < 0.12 ? p / 0.12 : (p < 0.45 ? 1 : (p < 0.65 ? 1 - (p - 0.45) / 0.2 : 0))
            return (y, a)
        } else {
            let q = clamp01((p - 0.15) / 0.4)
            let y = q * q * (3 - 2 * q) * 56 - 28
            let a = p < 0.15 ? p / 0.15 : (p < 0.72 ? 1 : (p < 0.9 ? 1 - (p - 0.72) / 0.18 : 0))
            return (y, a)
        }
    }
}

private struct SwipeHint: View {
    @State private var hint: GestureHint = .STEER

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HintMotion(hint: hint).id(hint).transition(.opacity)
            }
            .frame(width: 220, height: 100)
            .animation(.tween(250), value: hint)
            GameText("TAP TO ROLL", size: 24)
                .padding(.horizontal, 26)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 24, style: .circular)
                    .fill(LinearGradient(colors: [GameColors.Ocean, Color(argb: 0xFF3FB3F0)], startPoint: .leading, endPoint: .trailing)))
            Spacer().frame(height: 6)
            ZStack {
                GameText(hint.caption, size: 16, color: .white).id(hint).transition(.opacity)
            }
            .animation(.tween(250), value: hint)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(GestureHint.cycleSeconds))
                if Task.isCancelled { break }
                hint = hint.next
            }
        }
    }
}

/// The small looping animation above the pill: a dot on a track showing the current gesture.
private struct HintMotion: View {
    let hint: GestureHint
    private static let track = Color.white.opacity(0.35)

    var body: some View {
        switch hint {
        case .STEER:
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .circular).fill(Self.track).frame(width: 200, height: 10)
                HStack(spacing: 0) {
                    GameIcon(.LEFT, size: 22)
                    Spacer(minLength: 0)
                    GameIcon(.RIGHT, size: 22)
                }
                .frame(width: 200)
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    HintDot().offset(x: CGFloat(sin(t * 2 * .pi)) * 76)
                }
            }
        case .JUMP, .BACK:
            let jump = hint == .JUMP
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .circular).fill(Self.track).frame(width: 10, height: 84)
                GameIcon(.LEFT, size: 22)
                    .rotationEffect(.degrees(jump ? 90 : -90))
                    .frame(width: 22, height: 84, alignment: jump ? .top : .bottom)
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                    ZStack {
                        // Jump leaves a 3-dot trail; roll back is a single dot. Trail dots draw behind the lead.
                        ForEach((0..<(jump ? 3 : 1)).reversed(), id: \.self) { i in
                            let d = GestureHint.flickDot(jump: jump, t: t, index: i)
                            HintDot()
                                .scaleEffect(1 - 0.15 * CGFloat(i))
                                .opacity((1 - 0.35 * Double(i)) * d.alpha)
                                .offset(y: CGFloat(d.y))
                        }
                    }
                }
            }
        }
    }
}

private struct HintDot: View {
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white, Color(argb: 0xFFBFE9FF)], center: .center, startRadius: 0, endRadius: 19))
            .overlay(Circle().strokeBorder(GameColors.Ocean, lineWidth: 3))
            .frame(width: 38, height: 38)
    }
}

// MARK: - Dialog panels

private struct WinPanel: View {
    let w: WinInfo
    let onNext: () -> Void
    let onReplay: () -> Void
    let onHome: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let title: String = w.stars == 3 ? "PERFECT!" : (w.stars == 2 ? "GREAT!" : "COMPLETE!")
        WoodPanel(title: title) {
            GameText("LEVEL \(w.level) CLEARED", size: 20, color: Color(argb: 0xFFE6F7EC))
            Spacer().frame(height: 10)
            StarRow(w.stars, onStar: { i in
                g.sound.play(.STAR, 0.9, 1 + Float(i) * 0.12)
                g.haptics.click()
            })
            Spacer().frame(height: 12)
            HStack(spacing: 0) {
                GameIcon(.COIN, size: 30)
                Spacer().frame(width: 8)
                WinCoins(w: w)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 18, style: .circular).fill(Color.black.opacity(0.22)))
            Spacer().frame(height: 20)
            if w.level < LevelGenerator.MAX_LEVEL {
                WoodButton("NEXT LEVEL", onNext, icon: .SKIP, height: 68, textSize: 28).fillMaxWidth()
            } else {
                GameText("You beat every level!", size: 22, color: GameColors.Sun)
            }
            Spacer().frame(height: 8)
            HStack(spacing: 10) {
                WoodButton("REPLAY", onReplay, color: .GOLD, icon: .RETRY, height: 52, textSize: 18)
                WoodButton("HOME", onHome, color: .BLUE, icon: .HOME, height: 52, textSize: 18)
            }
        }
        .fillMaxWidth()
    }
}

/// "+N  (coins/total)" counting up 0.9 s after the panel opens (tween 800 ms).
private struct WinCoins: View {
    let w: WinInfo
    @State private var shown: Double = 0

    var body: some View {
        CoinCountText(value: shown, coins: w.coins, total: w.total)
            .task(id: w) {
                shown = 0
                try? await Task.sleep(nanoseconds: 900_000_000)
                if Task.isCancelled { return }
                withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.8)) { shown = Double(w.coins) }
            }
    }
}

private struct CoinCountText: View, Animatable {
    var value: Double
    let coins: Int
    let total: Int

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        GameText("+\(Int(value))  (\(coins)/\(total))", size: 22, color: GameColors.Sun)
    }
}

private struct FailPanel: View {
    let level: Int
    let onRetry: () -> Void
    let onSkip: () -> Void
    let onHome: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let pct = Int(g.controller.hud.progress * 100)
        WoodPanel(title: "SPLASH!") {
            SplashBadge().frame(width: 84, height: 84)
            GameText("You fell into the lagoon", size: 20, color: Color(argb: 0xFFE6F7EC))
            Spacer().frame(height: 6)
            GameText("\(pct)% of the way there", size: 17, color: GameColors.Sun)
            Spacer().frame(height: 18)
            WoodButton("TRY AGAIN", onRetry, icon: .RETRY, height: 66, textSize: 26).fillMaxWidth()
            Spacer().frame(height: 8)
            if level < LevelGenerator.MAX_LEVEL {
                WoodButton("SKIP LEVEL", onSkip, color: .GOLD, icon: .AD, height: 54, textSize: 20).fillMaxWidth()
                Spacer().frame(height: 8)
            }
            WoodButton("HOME", onHome, color: .BLUE, icon: .HOME, height: 48, textSize: 18).fillMaxWidth(0.7)
        }
        .fillMaxWidth()
    }
}

/// Ripples and droplets of the splash (1.4 s loop).
private struct SplashBadge: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = CGFloat(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4)
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height * 0.6)
                for i in 0..<3 {
                    let k = (t + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - size.width * 0.5 * k, y: c.y - size.height * 0.15 * k,
                                                      width: size.width * k, height: size.height * 0.3 * k)),
                               with: .color(Color.white.opacity(Double((1 - k) * 0.8))), lineWidth: 4 * PX)
                }
                let hh = sin(t * 3.1416)
                for i in 0..<7 {
                    let a = -3.1416 * (0.15 + CGFloat(i) / 6 * 0.7)
                    ctx.fill(circlePath(CGPoint(x: c.x + cos(a) * size.width * 0.35 * hh, y: c.y + sin(a) * size.height * 0.5 * hh),
                                        (5 + CGFloat(i % 2) * 2) * PX),
                             with: .color(Color(argb: 0xFFBFE9FF)))
                }
            }
        }
    }
}
