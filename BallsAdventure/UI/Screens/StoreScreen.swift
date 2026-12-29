import SwiftUI
import GameKit

/// Android `StoreScreen`: the selected ball spins in 3D behind the UI (store camera); arrows, swipes
/// and the thumbnail row browse the 32 balls; Select or unlock.
struct StoreScreen: View {
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var viewed: Int
    /// Name card on show; trails `viewed` by one frame so the outgoing card slides the right way.
    @State private var shownName: Int
    @State private var forward = true
    @State private var askUnlock = false
    @State private var askBuy = false
    /// Re-evaluates rentals once a minute while the store is open.
    @State private var now = ProgressRepository.nowMs()
    @State private var unlockPop = 0
    @State private var dragAcc: CGFloat = 0

    init(_ nav: Navigator) {
        self.nav = nav
        let sel = AppGraph.shared.progress.state.selectedBall
        _viewed = State(initialValue: sel)
        _shownName = State(initialValue: sel)
    }

    private var count: Int { BallCatalog.count }

    var body: some View {
        let progress = g.progress.state
        let owned = progress.isBallUnlocked(viewed)
        let unlocked = progress.isBallUsable(viewed, now)
        let rentLeft = owned ? 0 : progress.rentalLeft(viewed, now)
        let unlockAt = BallCatalog.unlockLevel[viewed]
        let selected = progress.selectedBall == viewed
        ScrollViewReader { proxy in
            GeometryReader { geo in
                let width = geo.size.width
                ZStack {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Color(argb: 0x99062420), .clear], startPoint: .top, endPoint: .bottom).frame(height: 200)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.clear, Color(argb: 0xCC062420)], startPoint: .top, endPoint: .bottom).frame(height: 330)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                    // swipe anywhere in the middle to browse
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .gesture(DragGesture(minimumDistance: 10)
                            .onChanged { v in dragAcc = v.translation.width }
                            .onEnded { _ in
                                if dragAcc < -80 * PX { go(1) } else if dragAcc > 80 * PX { go(-1) }
                                dragAcc = 0
                            })

                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            RoundButton(.BACK, { nav.pop() })
                            Spacer().frame(width: 10)
                            GameText("BALLS", size: 32).frame(maxWidth: .infinity, alignment: .leading)
                            CoinCounter(coins: progress.coins)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        Spacer().frame(height: 4)
                        ZStack {
                            BallNameCard(id: shownName, count: count, unlockedCount: progress.unlockedBallCount)
                                .id(shownName)
                                .transition(nameTransition(width))
                        }
                        .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                        // lock badge over the 3D ball
                        VStack(spacing: 6) {
                            if !unlocked {
                                HStack(spacing: 0) {
                                    GameIcon(.LOCK, size: 24)
                                    Spacer().frame(width: 8)
                                    GameText("LOCKED", size: 20)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 20, style: .circular).fill(Color(argb: 0xCC8A1F10)))
                                .pulseScale(0.92, 1.08, period: 800)
                            } else if rentLeft > 0 {
                                GameText("1-DAY BALL · \(Self.timeLeft(rentLeft)) LEFT", size: 16, color: .white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .circular).fill(Color(argb: 0xCC1F5E8A)))
                            }
                            if !owned && unlockAt <= LevelGenerator.MAX_LEVEL {
                                GameText("Clear level \(unlockAt) to keep it forever.", size: 15, color: GameColors.SkyPale, maxLines: 2)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 76)
                        Spacer().frame(height: 134)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 10) {
                                ForEach(0..<count, id: \.self) { id in
                                    Thumb(id: id, active: id == viewed, unlocked: progress.isBallUsable(id, now), selected: progress.selectedBall == id) {
                                        select(id)
                                    }
                                    .id(id)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .frame(height: 86)
                        Spacer().frame(height: 14)
                        Group {
                            if selected {
                                WoodButton("SELECTED", {}, color: .WOOD, icon: .CHECK, height: 66, textSize: 26)
                            } else if unlocked {
                                WoodButton("SELECT", { g.progress.selectBall(viewed) }, color: .GREEN, icon: .BALL, height: 66, textSize: 26)
                            } else {
                                VStack(spacing: 8) {
                                    WoodButton("BUY FOR 1 DAY · \(BallCatalog[viewed].rarity.price)", { askBuy = true },
                                               color: .GOLD, icon: .COIN, height: 62, textSize: 20)
                                        .fillMaxWidth()
                                    WoodButton(AdCopy.rentBall, { askUnlock = true }, color: .BLUE, icon: .AD, height: 48, textSize: 17)
                                        .fillMaxWidth(0.8)
                                }
                            }
                        }
                        .fillMaxWidth()
                        .padding(.horizontal, 28)
                        .padding(.bottom, 26)
                        .popScale(trigger: unlockPop, from: 0.8, spring: .compose(dampingRatio: 0.4, stiffness: Stiffness.Medium))
                    }

                    // side arrows at the ball's height
                    HStack(spacing: 0) {
                        RoundButton(.LEFT, { go(-1) }, size: 52, color: .WOOD).padding(.leading, 10)
                        Spacer(minLength: 0)
                        RoundButton(.RIGHT, { go(1) }, size: 52, color: .WOOD).padding(.trailing, 10)
                    }

                    WatchAdDialog(
                        visible: askUnlock,
                        title: "NEW BALL",
                        message: AdCopy.rentBallMessage(BallCatalog[viewed].name),
                        onWatch: {
                            askUnlock = false
                            let id = viewed
                            g.ads.show(.unlockBall, onReward: {
                                let t = ProgressRepository.nowMs()
                                g.progress.rentBall(id, nowMs: t)
                                g.progress.selectBall(id, nowMs: t)
                                now = t
                                g.playUnlock()
                            })
                        },
                        onDismiss: { askUnlock = false }
                    ) {
                        BallThumb(viewed).frame(width: 100, height: 100)
                    }

                    BuyBallDialog(visible: askBuy, id: viewed, coins: progress.coins, onBuy: {
                        askBuy = false
                        let t = ProgressRepository.nowMs()
                        if g.progress.buyBall(viewed, nowMs: t) {
                            g.progress.selectBall(viewed, nowMs: t)
                            now = t
                            g.playUnlock()
                        }
                    }, onDismiss: { askBuy = false })
                }
            }
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
                now = ProgressRepository.nowMs()
                g.progress.expireRentals(nowMs: now)
            }
            .onAppear {
                now = ProgressRepository.nowMs()
                g.progress.expireRentals(nowMs: now)
                g.controller.showStore()
                unlockPop += 1
            }
            .onChange(of: viewed, initial: true) { _, v in
                g.controller.selectBall(v)
                withAnimation(.composeDefault) { proxy.scrollTo(max(v - 2, 0), anchor: .leading) }
            }
            .onChange(of: progress.unlockedBalls) { _, _ in unlockPop += 1 }
            .onChange(of: progress.ballRentals) { _, _ in unlockPop += 1 }
            .onDisappear {
                g.controller.selectBall(g.progress.state.selectedBall)
                g.controller.leaveStore()
            }
        }
    }

    static func timeLeft(_ ms: Int64) -> String {
        let m = Int((ms + 59_999) / 60_000)
        return m >= 60 ? "\(m / 60)H \(m % 60)M" : "\(m)M"
    }

    private func nameTransition(_ width: CGFloat) -> AnyTransition {
        let dir: CGFloat = forward ? 1 : -1
        return .asymmetric(
            insertion: AnyTransition.offset(x: dir * width / 3).combined(with: .opacity).animation(.composeDefault),
            removal: AnyTransition.offset(x: -dir * width / 3).combined(with: .opacity).animation(.composeDefault))
    }

    private func go(_ delta: Int) {
        let next = (viewed + delta + count) % count
        show(next, forward: delta > 0)
    }

    private func select(_ id: Int) {
        show(id, forward: id > viewed)
    }

    private func show(_ id: Int, forward fwd: Bool) {
        forward = fwd
        viewed = id
        DispatchQueue.main.async {
            withAnimation(.composeDefault) { shownName = id }
        }
    }
}

private struct BallNameCard: View {
    let id: Int
    let count: Int
    let unlockedCount: Int

    var body: some View {
        let def = BallCatalog[id]
        VStack(spacing: 0) {
            GameText(def.name.uppercased(), size: 30, color: .white)
            GameText(def.rarity.label, size: 13, color: .white, outline: Color(argb: 0xFF1B2B28), maxLines: 1)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color(argb: def.rarity.color).opacity(0.85)))
                .padding(.top, 2)
            GameText("\(id + 1) / \(count)  ·  \(unlockedCount) unlocked", size: 14, color: GameColors.SkyPale)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Thumb: View {
    let id: Int
    let active: Bool
    let unlocked: Bool
    let selected: Bool
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        Pressable(label: BallCatalog[id].name, action: { g.click(); onClick() }) { _ in
            ZStack {
                Circle()
                    .fill(active ? Color(argb: 0x5539A7FF) : Color(argb: 0x44000000))
                    .overlay(Circle().strokeBorder(active ? GameColors.Sun : Color.white.opacity(0.35), lineWidth: active ? 3 : 2))
                    .frame(width: 70, height: 70)
                BallThumb(id, locked: !unlocked).frame(width: 56, height: 56)
                if !unlocked {
                    ZStack {
                        Circle().fill(GameColors.Coral)
                        GameIcon(.LOCK, size: 14)
                    }
                    .frame(width: 24, height: 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                if selected {
                    ZStack {
                        Circle().fill(GameColors.Moss)
                        GameIcon(.CHECK, size: 13)
                    }
                    .frame(width: 22, height: 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(width: 78, height: 78)
        }
        .scaleEffect(active ? 1.12 : 1)
        .animation(.compose(dampingRatio: 0.5, stiffness: Stiffness.Medium), value: active)
    }
}

/// Android 1.1 "Buy it for N coins?" prompt: a one-day rental paid with coins.
private struct BuyBallDialog: View {
    let visible: Bool
    let id: Int
    let coins: Int
    let onBuy: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let def = BallCatalog[id]
        let price = def.rarity.price
        let enough = coins >= price
        let unlockAt = BallCatalog.unlockLevel[id]
        GameDialog(visible, onDismiss: onDismiss) {
            WoodPanel(title: def.name.uppercased()) {
                BallThumb(id).frame(width: 100, height: 100).pulseScale(0.94, 1.06)
                Spacer().frame(height: 8)
                HStack(spacing: 6) {
                    GameText("Buy it for \(price)", size: 20, color: .white)
                    GameIcon(.COIN, size: 24)
                    GameText("coins?", size: 20, color: .white)
                }
                Spacer().frame(height: 6)
                GameText("You can use this ball for only one day. After 24 hours it locks again.", size: 15,
                         color: Color(argb: 0xFFEAF8EE), maxLines: 3)
                if unlockAt <= LevelGenerator.MAX_LEVEL {
                    Spacer().frame(height: 4)
                    GameText("Clear level \(unlockAt) to keep it forever.", size: 15, color: GameColors.SkyPale, maxLines: 2)
                }
                if !enough {
                    Spacer().frame(height: 6)
                    GameText("You need \(price - coins) more coins.", size: 16, color: GameColors.Coral, maxLines: 2)
                }
                Spacer().frame(height: 14)
                WoodButton("BUY", onBuy, color: .GOLD, icon: .COIN, enabled: enough).fillMaxWidth()
                Spacer().frame(height: 8)
                WoodButton("CANCEL", onDismiss, color: .GRAY, height: 46, textSize: 18).fillMaxWidth(0.75)
            }
            .fillMaxWidth()
        }
    }
}
