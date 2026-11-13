import Foundation
import Observation

// Android `ui/screens/Navigation.kt`: screens, legal documents and the tiny back-stack navigator.

enum LegalDoc: String, CaseIterable, Hashable {
    case PRIVACY, TERMS

    var title: String {
        switch self {
        case .PRIVACY: return "Privacy Policy"
        case .TERMS: return "Terms & Conditions"
        }
    }

    /// Bundled page (Android `file:///android_asset/legal/<asset>.html`), in `Resources/Legal`.
    var asset: String {
        switch self {
        case .PRIVACY: return "privacy_policy"
        case .TERMS: return "terms_conditions"
        }
    }

    var url: URL? {
        Bundle.main.url(forResource: asset, withExtension: "html")
            ?? Bundle.main.url(forResource: asset, withExtension: "html", subdirectory: "Legal")
    }
}

enum Screen: Hashable, CustomStringConvertible {
    case Splash
    case Onboarding
    case Home
    case Game(level: Int)
    case Levels
    case Store
    case Settings
    case Legal(doc: LegalDoc)

    /// Screens that let the 3D world show through.
    var showsWorld: Bool {
        switch self {
        case .Home, .Game, .Store: return true
        default: return false
        }
    }

    var isGame: Bool {
        if case .Game = self { return true }
        return false
    }

    /// AnimatedContent `contentKey`: every game shares one key, so Game → Game does not animate.
    var contentKey: String { isGame ? "game" : description }

    var description: String {
        switch self {
        case .Splash: return "Splash"
        case .Onboarding: return "Onboarding"
        case .Home: return "Home"
        case .Game(let level): return "Game(level=\(level))"
        case .Levels: return "Levels"
        case .Store: return "Store"
        case .Settings: return "Settings"
        case .Legal(let doc): return "Legal(doc=\(doc.rawValue))"
        }
    }
}

@MainActor
@Observable
final class Navigator {
    private(set) var stack: [Screen]
    private(set) var forward = true
    var current: Screen { stack[stack.count - 1] }
    var canGoBack: Bool { stack.count > 1 }

    @ObservationIgnored private var lastNav: TimeInterval = -1

    init(_ start: Screen) {
        stack = [start]
    }

    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func debounced() -> Bool {
        let now = Self.now()
        if now - lastNav < 0.35 { return true }
        lastNav = now
        return false
    }

    /// Ignores duplicate or too-quick pushes so a double tap can't stack the same screen twice.
    func push(_ s: Screen) {
        let cur = current
        if cur == s || (s.isGame && cur.isGame) { return }
        if debounced() { return }
        forward = true
        stack.append(s)
    }

    @discardableResult
    func pop() -> Bool {
        if stack.count <= 1 { return false }
        if debounced() { return true }
        forward = false
        stack.removeLast()
        return true
    }

    /// Pops everything above the first `Home`.
    func popToHome() {
        guard let i = stack.firstIndex(of: .Home) else { reset(.Home); return }
        if i == stack.count - 1 { return }
        lastNav = Self.now()
        forward = false
        while stack.count > i + 1 { stack.removeLast() }
    }

    /// Replace the whole stack (e.g. Splash → Home).
    func reset(_ s: Screen) {
        forward = true
        stack = [s]
    }

    func replace(_ s: Screen) {
        if debounced() { return }
        forward = true
        stack[stack.count - 1] = s
    }
}
