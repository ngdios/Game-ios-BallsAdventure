import SwiftUI
import GameKit

/// Which AnimatedContent transform runs between two screens (Android `AppRoot` transitionSpec).
private enum NavTransition {
    /// Out of the splash: fadeIn(500) / fadeOut(500).
    case splash
    /// To or from a game: fadeIn(350) + scaleIn(350, 1.06) / fadeOut(250) + scaleOut(250, 0.96).
    case game
    /// Push: slide in from +w/3 with fadeIn(320) / slide out to −w/4 (320) with fadeOut(220).
    case forward
    /// Pop: slide in from −w/3 with fadeIn(320) / slide out to +w/4 (320) with fadeOut(220).
    case back

    static func between(_ from: Screen, _ to: Screen, forward: Bool) -> NavTransition {
        if from == .Splash { return .splash }
        if to.isGame || from.isGame { return .game }
        return forward ? .forward : .back
    }

    func transition(width: CGFloat) -> AnyTransition {
        switch self {
        case .splash:
            return .asymmetric(insertion: AnyTransition.opacity.animation(.tween(500)),
                               removal: AnyTransition.opacity.animation(.tween(500)))
        case .game:
            return .asymmetric(
                insertion: AnyTransition.opacity.animation(.tween(350))
                    .combined(with: AnyTransition.scale(scale: 1.06).animation(.tween(350))),
                removal: AnyTransition.opacity.animation(.tween(250))
                    .combined(with: AnyTransition.scale(scale: 0.96).animation(.tween(250))))
        case .forward:
            return .asymmetric(
                insertion: AnyTransition.offset(x: width / 3).animation(.tween(320))
                    .combined(with: AnyTransition.opacity.animation(.tween(320))),
                removal: AnyTransition.offset(x: -width / 4).animation(.tween(320))
                    .combined(with: AnyTransition.opacity.animation(.tween(220))))
        case .back:
            return .asymmetric(
                insertion: AnyTransition.offset(x: -width / 3).animation(.tween(320))
                    .combined(with: AnyTransition.opacity.animation(.tween(320))),
                removal: AnyTransition.offset(x: width / 4).animation(.tween(320))
                    .combined(with: AnyTransition.opacity.animation(.tween(220))))
        }
    }
}

/// Android `AppRoot`: the live 3D world behind every screen, the animated navigation host and the
/// per-screen side effects (world on/off, menu music, whoosh).
struct AppRoot: View {
    @Environment(AppGraph.self) private var g
    @State private var nav = Navigator(.Splash)
    /// The screen on show; trails `nav.current` by one frame so the outgoing screen gets the right exit.
    @State private var shown: Screen = .Splash
    @State private var transition: NavTransition = .splash
    @State private var layer = 0
    /// Keep the 3D world rendering only while it is visible.
    @State private var worldActive = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                GameColors.LagoonDeep.ignoresSafeArea()
                // Android MainActivity: MSAA only on the High quality setting (read once at start-up).
                GameSurfaceView(controller: g.controller, active: worldActive, msaa: g.settings.state.quality == 2)
                    .ignoresSafeArea()
                screen(shown)
                    .id(shown.contentKey)
                    .transition(transition.transition(width: geo.size.width))
                    .zIndex(Double(layer))
            }
        }
        .onChange(of: nav.current) { _, next in
            // 1) Re-render the outgoing screen with the transition for this move, 2) swap next frame.
            transition = NavTransition.between(shown, next, forward: nav.forward)
            DispatchQueue.main.async {
                let target = nav.current
                if target.contentKey == shown.contentKey { shown = target; return }
                layer += 1
                withAnimation(.tween(320)) { shown = target }
            }
        }
        .task(id: nav.current) {
            let current = nav.current
            if current.showsWorld {
                worldActive = true
            } else {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                worldActive = false
            }
            if !current.isGame && current != .Splash { g.music.play(.MENU) }
            if current != .Splash { g.sound.play(.WHOOSH, 0.35, minGapMs: 200) }
        }
        .task {
            // load the current level behind the splash
            g.controller.showHome(g.progress.state.currentLevel)
        }
    }

    @ViewBuilder
    private func screen(_ screen: Screen) -> some View {
        switch screen {
        case .Splash:
            SplashScreen {
                if g.settings.state.onboardingDone { nav.reset(.Home) } else { nav.reset(.Onboarding) }
            }
        case .Onboarding:
            OnboardingScreen {
                g.updateSettings { $0.onboardingDone = true }
                if nav.canGoBack { nav.pop() } else { nav.reset(.Home) }
            }
        case .Home:
            HomeScreen(nav)
        case .Game(let level):
            GameScreen(level, nav)
        case .Levels:
            LevelsScreen(nav)
        case .Store:
            StoreScreen(nav)
        case .Settings:
            SettingsScreen(nav)
        case .Legal(let doc):
            LegalScreen(doc, nav)
        }
    }
}
