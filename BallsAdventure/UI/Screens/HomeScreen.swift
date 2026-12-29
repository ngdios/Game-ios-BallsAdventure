import SwiftUI
import GameKit

/// Android `HomeScreen`: the live 3D lagoon (attract mode) behind the logo, the level strip,
/// counters, the side tabs and the pulsing PLAY button.
struct HomeScreen: View {
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var intro: CGFloat = 0
    @State private var showDaily = false
    @State private var today = ProgressRepository.today()

    init(_ nav: Navigator) { self.nav = nav }

    var body: some View {
        let progress = g.progress.state
        let level = progress.currentLevel
        ZStack {
            // scrims for legibility over the live scene
            VStack(spacing: 0) {
                LinearGradient(colors: [Color(argb: 0x99062420), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 260)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, Color(argb: 0xAA062420)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 240)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    RoundButton(.SETTINGS, { nav.push(.Settings) })
                    Spacer(minLength: 0)
                    StarCounter(stars: progress.totalStars)
                    Spacer().frame(width: 8)
                    CoinCounter(coins: progress.coins)
                }
                Spacer().frame(height: 6)
                Logo()
                    .offset(y: (1 - intro) * -200 * PX)
                    .opacity(Double(intro))
                Spacer().frame(height: 14)
                LevelStrip(current: level, unlocked: progress.isLevelUnlocked, stars: progress.starsFor)
                    .opacity(Double(intro))
                Spacer().frame(height: 10)
                GameText("LEVEL \(level)", size: 44, color: .white)
                    .scaleEffect(0.6 + 0.4 * intro)
                GameText(Palette.all[LevelGenerator.palette(level)].name.uppercased(), size: 15, color: GameColors.SkyPale)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            VStack(alignment: .trailing, spacing: 14) {
                SideTab(label: "BALLS", icon: .BALL, color: GameColors.Ocean) { nav.push(.Store) }
                SideTab(label: "LEVELS", icon: .GRID, color: GameColors.Wood) { nav.push(.Levels) }
                SideTab(label: "DAILY", icon: .GIFT, color: GameColors.Coral, badge: progress.dailyDay(today) > 0) {
                    today = ProgressRepository.today()
                    showDaily = true
                }
            }
            .offset(x: (1 - intro) * 300 * PX, y: 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)

            VStack(spacing: 0) {
                PlayButton(level: level, nav: nav)
                Spacer().frame(height: 14)
                HStack(spacing: 0) {
                    SwipeGlyph().frame(width: 26, height: 26)
                    Spacer().frame(width: 8)
                    GameText("Swipe to steer · Don't fall in!", size: 15)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 22, style: .circular).fill(Color(argb: 0x66062420)))
            }
            .padding(.bottom, 36)
            .offset(y: (1 - intro) * 300 * PX)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .overlay {
            DailyRewardDialog(visible: showDaily, progress: progress, today: today, onClaim: {
                if g.progress.claimDaily(today: today) > 0 { g.playUnlock() }
                showDaily = false
            }, onDismiss: { showDaily = false })
        }
        .onChange(of: level, initial: true) { _, l in g.controller.showHome(l) }
        .onAppear {
            withAnimation(.compose(dampingRatio: 0.7, stiffness: 220)) { intro = 1 }
            today = ProgressRepository.today()
            // pops up by itself once per launch when today's reward is waiting
            if !DailyRewardPrompt.shown && g.progress.state.dailyDay(today) > 0 {
                DailyRewardPrompt.shown = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showDaily = true }
            }
            g.promptNotificationsOnce()
        }
    }
}

/// The PLAY button reads the HUD on its own so HUD updates only redraw this button.
private struct PlayButton: View {
    let level: Int
    let nav: Navigator
    @Environment(AppGraph.self) private var g

    var body: some View {
        let loading = g.controller.hud.loading
        WoodButton(loading ? "LOADING…" : "PLAY", { if !g.controller.hud.loading { nav.push(.Game(level: level)) } },
                   color: .GREEN, icon: .PLAY, height: 76, textSize: 34)
            .pulseScale(0.97, 1.05, period: 900)
            .fillMaxWidth(0.72)
    }
}

private struct Logo: View {
    var body: some View {
        VStack(spacing: 0) {
            GameText("BALLS", size: 54, color: GameColors.Sun, outline: GameColors.WoodDark, maxLines: 1)
            GameText("ADVENTURE", size: 30, color: .white, outline: GameColors.LagoonDeep, maxLines: 1)
                .offset(y: -10)
        }
        .pulseOffsetY(-4 * PX, 4 * PX, period: 1800)
    }
}

/// Two little arrows: swipe left / right.
struct SwipeGlyph: View {
    var body: some View {
        ZStack {
            GameIcon(.LEFT, size: 14).frame(maxWidth: .infinity, alignment: .leading)
            GameIcon(.RIGHT, size: 14).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

private struct SideTab: View {
    let label: String
    let icon: IconKind
    let color: Color
    var badge = false
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 26, bottomLeadingRadius: 26, style: .circular)
        let c = color
        Pressable(label: label, action: { g.click(); onClick() }) { pressed in
            HStack(spacing: 0) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.22))
                    GameIcon(icon, size: 24)
                    if badge {
                        Circle().fill(GameColors.Sun)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                            .frame(width: 14, height: 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .pulseScale(0.85, 1.15, period: 700)
                    }
                }
                .frame(width: 38, height: 38)
                Spacer().frame(width: 10)
                GameText(label, size: 20, maxLines: 1)
            }
            .padding(.leading, 12)
            .padding(.trailing, 22)
            .padding(.vertical, 10)
            .background(LinearGradient(colors: [c.opacity(0.95), c.scaled(0.7)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.white.opacity(0.4), lineWidth: 2.5))
            .clipShape(shape)
            .background(shape.fill(c).elevation(8))
            .scaleEffect(x: 1, y: pressed ? 0.95 : 1)
            .offset(x: pressed ? 10 * PX : 0)
        }
    }
}

/// Five upcoming stops (every 10th level is a challenge, marked with a crown).
private struct LevelStrip: View {
    let current: Int
    let unlocked: (Int) -> Bool
    let stars: (Int) -> Int

    var body: some View {
        let start = ((current - 1) / 5) * 5 + 1
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                let n = start + i
                if n <= LevelGenerator.MAX_LEVEL {
                    if i > 0 {
                        RoundedRectangle(cornerRadius: 3, style: .circular)
                            .fill(unlocked(n) ? GameColors.Cream : Color.white.opacity(0.35))
                            .frame(width: 14, height: 5)
                    }
                    StripNode(n: n, isCurrent: n == current, done: stars(n) > 0)
                }
            }
        }
    }
}

private struct StripNode: View {
    let n: Int
    let isCurrent: Bool
    let done: Bool

    var body: some View {
        let challenge = n % 10 == 0
        let bg: Color = isCurrent ? GameColors.Ocean : done ? GameColors.Moss : challenge ? GameColors.Coral : Color(argb: 0xFF7A8C88)
        let d: CGFloat = isCurrent ? 46 : 38
        ZStack {
            Circle().fill(LinearGradient(colors: [bg, bg.scaled(0.75)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color.white.opacity(isCurrent ? 0.95 : 0.55), lineWidth: 3)
            if challenge && !isCurrent && !done {
                GameIcon(.CROWN, size: 20, tint: GameColors.Sun)
            } else {
                GameText("\(n)", size: n >= 1000 ? 12 : (isCurrent ? 18 : 15), maxLines: 1)
            }
        }
        .frame(width: d, height: d)
        .background(Circle().fill(bg).elevation(4))
        .pulseScale(0.92, 1.1, period: 800, enabled: isCurrent)
    }
}
