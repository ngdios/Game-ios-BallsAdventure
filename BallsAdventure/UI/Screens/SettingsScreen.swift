import SwiftUI
import GameKit

/// Android `SettingsScreen`: sound / music / haptics toggles and volumes, steering sensitivity,
/// graphics quality, legal pages, tutorial replay and progress reset.
struct SettingsScreen: View {
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var confirmReset = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    init(_ nav: Navigator) { self.nav = nav }

    var body: some View {
        let s = g.settings.state
        ZStack {
            LagoonBackground()
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    RoundButton(.BACK, { nav.pop() })
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        WoodPanel(title: "SETTINGS") {
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                ToggleTile(.MUSIC, "Music", s.musicOn) { g.updateSettings { $0.musicOn.toggle() } }
                                Spacer(minLength: 0)
                                ToggleTile(.SOUND, "Sound FX", s.sfxOn) { g.updateSettings { $0.sfxOn.toggle() } }
                                Spacer(minLength: 0)
                                ToggleTile(.VIBRATE, "Haptics", s.hapticsOn) { g.updateSettings { $0.hapticsOn.toggle() } }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                            Spacer().frame(height: 18)
                            SliderRow(label: "Music volume", value: s.musicVolume) { v in g.updateSettings { $0.musicVolume = v } }
                            SliderRow(label: "Sound volume", value: s.sfxVolume) { v in g.updateSettings { $0.sfxVolume = v } }
                            SliderRow(label: "Steering sensitivity", value: (s.sensitivity - 0.5) / 1.3,
                                      display: "\(Int(s.sensitivity * 100))%") { v in g.updateSettings { $0.sensitivity = 0.5 + v * 1.3 } }
                            Spacer().frame(height: 6)
                            SectionLabel("Graphics").frame(maxWidth: .infinity, alignment: .leading)
                            Spacer().frame(height: 6)
                            Segmented(options: ["AUTO", "LOW", "HIGH"], selected: s.quality) { q in g.updateSettings { $0.quality = q } }
                            Spacer().frame(height: 4)
                            GameText(s.quality == 1 ? "Smoothest: no water reflections"
                                     : s.quality == 2 ? "Best looking: full reflections" : "Adjusts to keep the game smooth",
                                     size: 13, color: Color(argb: 0xFFCFEBDC))
                        }
                        .fillMaxWidth()
                        Spacer().frame(height: 18)
                        LinkRow(icon: .SHIELD, label: "Privacy Policy") { nav.push(.Legal(doc: .PRIVACY)) }
                        Spacer().frame(height: 10)
                        LinkRow(icon: .DOC, label: "Terms & Conditions") { nav.push(.Legal(doc: .TERMS)) }
                        Spacer().frame(height: 10)
                        LinkRow(icon: .EYE, label: "Replay tutorial") { nav.push(.Onboarding) }
                        Spacer().frame(height: 18)
                        WoodButton("RESET PROGRESS", { confirmReset = true }, color: .RED, icon: .RETRY, height: 50, textSize: 18)
                            .fillMaxWidth(0.8)
                        Spacer().frame(height: 16)
                        GameText("Balls Adventure · v\(version)", size: 14, color: Color(argb: 0xFFE8F4EC))
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 30)
                }
            }
            GameDialog(confirmReset, onDismiss: { confirmReset = false }) {
                WoodPanel(title: "RESET?") {
                    GameText("This deletes all your stars, coins, unlocked levels and balls. This can't be undone.",
                             size: 17, color: Color(argb: 0xFFEAF8EE), maxLines: 4)
                    Spacer().frame(height: 18)
                    WoodButton("YES, RESET", {
                        g.progress.reset()
                        g.controller.selectBall(0)
                        confirmReset = false
                    }, color: .RED).fillMaxWidth()
                    Spacer().frame(height: 8)
                    WoodButton("CANCEL", { confirmReset = false }, color: .GRAY, height: 46, textSize: 18).fillMaxWidth(0.75)
                }
                .fillMaxWidth()
            }
        }
    }
}

private struct SliderRow: View {
    let label: String
    let value: Float
    var display: String?
    let onChange: (Float) -> Void

    init(label: String, value: Float, display: String? = nil, onChange: @escaping (Float) -> Void) {
        self.label = label
        self.value = value
        self.display = display
        self.onChange = onChange
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SectionLabel(label).frame(maxWidth: .infinity, alignment: .leading)
                GameText(display ?? "\(Int(value * 100))%", size: 15, color: GameColors.Sun)
            }
            GameSlider(value, onChange)
        }
        .padding(.vertical, 4)
    }
}

private struct Segmented: View {
    let options: [String]
    let selected: Int
    let onSelect: (Int) -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<options.count, id: \.self) { i in
                let on = i == selected
                let shape = RoundedRectangle(cornerRadius: 11, style: .circular)
                Pressable(label: options[i], action: { g.click(); onSelect(i) }) { _ in
                    GameText(options[i], size: 16, color: on ? GameColors.Cream : Color(argb: 0xFFB5CFC3), maxLines: 1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(shape.fill(on ? GameColors.Moss : .clear))
                        .overlay(shape.strokeBorder(on ? GameColors.Leaf : .clear, lineWidth: on ? 2 : 0))
                }
            }
        }
        .padding(4)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(Color.black.opacity(0.28)))
    }
}

private struct LinkRow: View {
    let icon: IconKind
    let label: String
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .circular)
        Pressable(label: label, action: { g.click(); onClick() }) { _ in
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .circular).fill(GameColors.Wood)
                    GameIcon(icon, size: 22)
                }
                .frame(width: 36, height: 36)
                Spacer().frame(width: 12)
                GameText(label, size: 19, align: .leading, maxLines: 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                GameIcon(.RIGHT, size: 18, tint: Color(argb: 0xFFCFEBDC))
            }
            .padding(.horizontal, 16)
            .frame(height: 58)
            .frame(maxWidth: .infinity)
            .background(shape.fill(Color(argb: 0xCC1E5B4C)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 2))
        }
    }
}
