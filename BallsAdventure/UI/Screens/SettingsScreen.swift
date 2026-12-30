import SwiftUI
import GameKit

/// Android 1.1 `SettingsScreen`: sound / music / haptics toggles and volumes, steering sensitivity,
/// ball speed, an "Alerts & privacy" panel (notifications, share data), legal pages, tutorial replay,
/// contact e-mail and progress reset. Drawn with the 1.1 glossy controls (GlossUi.swift).
struct SettingsScreen: View {
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var confirmReset = false
    @State private var toast: String?
    @State private var toastId = 0
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    static let contactEmail = "store.ngdtechnolab@gmail.com"

    init(_ nav: Navigator) { self.nav = nav }

    var body: some View {
        let s = g.settings.state
        let allowed = g.reminders.systemAllowed
        let blocked = s.notifications && g.reminders.status == .denied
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
                        GlossPanel(title: "SETTINGS") {
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                GlossToggleTile(.MUSIC, "Music", s.musicOn) { g.updateSettings { $0.musicOn.toggle() } }
                                Spacer(minLength: 0)
                                GlossToggleTile(.SOUND, "Sound FX", s.sfxOn) { g.updateSettings { $0.sfxOn.toggle() } }
                                Spacer(minLength: 0)
                                GlossToggleTile(.VIBRATE, "Haptics", s.hapticsOn) { g.updateSettings { $0.hapticsOn.toggle() } }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: 300)
                            Spacer().frame(height: 18)
                            SliderRow(label: "Music volume", value: s.musicVolume) { v in g.updateSettings { $0.musicVolume = v } }
                            SliderRow(label: "Sound volume", value: s.sfxVolume) { v in g.updateSettings { $0.sfxVolume = v } }
                            SliderRow(label: "Steering sensitivity", value: (s.sensitivity - 0.5) / 1.3,
                                      display: "\(Int(s.sensitivity * 100))%") { v in g.updateSettings { $0.sensitivity = 0.5 + v * 1.3 } }
                            Spacer().frame(height: 6)
                            SectionLabel("Ball speed").fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                            Spacer().frame(height: 6)
                            GlossSegmented(options: ["SLOW", "MEDIUM", "FAST"], selected: s.ballSpeed) { v in g.updateSettings { $0.ballSpeed = v } }
                            Spacer().frame(height: 4)
                            GameText(s.ballSpeed == 0 ? "Relaxed rolling, more time to steer"
                                     : s.ballSpeed == 2 ? "Quick rolling for experts" : "Normal rolling speed",
                                     size: 13, color: GlossColors.mint)
                            Spacer().frame(height: 6)
                            SectionLabel("Graphics").fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                            Spacer().frame(height: 6)
                            GlossSegmented(options: ["AUTO", "LOW", "HIGH"], selected: s.quality.coerceIn(0, 2)) { q in g.updateSettings { $0.quality = q } }
                            Spacer().frame(height: 4)
                            GameText(Self.graphicsCaption(s.quality), size: 13, color: GlossColors.mint)
                        }
                        .fillMaxWidth()
                        Spacer().frame(height: 18)
                        GlossPanel(title: "ALERTS & PRIVACY") {
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                GlossToggleTile(.BELL, "Notifications", s.notifications && allowed) { g.toggleNotifications() }
                                    .frame(width: 110)
                                Spacer().frame(width: 10)
                                GlossToggleTile(.SHIELD, "Share data", s.shareData) { g.updateSettings { $0.shareData.toggle() } }
                                    .frame(width: 110)
                                Spacer(minLength: 0)
                            }
                            Spacer().frame(height: 10)
                            GameText(blocked ? "Notifications are off in iPhone Settings. Tap the bell to allow them again."
                                     : "Notifications: daily reward reminders and news about new levels and balls.",
                                     size: 13, color: GlossColors.mint, maxLines: 3)
                            Spacer().frame(height: 6)
                            GameText("Share data: anonymous game stats and crash reports that help us fix bugs. No ad tracking, no account.",
                                     size: 13, color: GlossColors.mint, maxLines: 3)
                        }
                        .fillMaxWidth()
                        Spacer().frame(height: 20)
                        GlossLinkRow(icon: .SHIELD, label: "Privacy Policy") { nav.push(.Legal(doc: .PRIVACY)) }
                        Spacer().frame(height: 12)
                        GlossLinkRow(icon: .DOC, label: "Terms & Conditions") { nav.push(.Legal(doc: .TERMS)) }
                        Spacer().frame(height: 12)
                        GlossLinkRow(icon: .EYE, label: "Replay tutorial") { nav.push(.Onboarding) }
                        Spacer().frame(height: 12)
                        GlossLinkRow(icon: .MAIL, label: "Contact us") { contactUs() }
                        Spacer().frame(height: 20)
                        GlossButton("RESET PROGRESS", { confirmReset = true }, color: .RED, icon: .RETRY, height: 50, textSize: 20)
                            .fillMaxWidth(0.8)
                        Spacer().frame(height: 18)
                        GameText("Balls Adventure · v\(version)", size: 14, color: Color(argb: 0xFFE8F4EC))
                        GameText(Self.contactEmail, size: 14, color: Color(argb: 0xFFE8F4EC), maxLines: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
            }
            VStack {
                Spacer()
                if let toast {
                    GameText(toast, size: 15, maxLines: 2)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color(argb: 0xE6062C36)))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 40)
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
            .animation(.tween(200), value: toast)
            GameDialog(confirmReset, onDismiss: { confirmReset = false }) {
                GlossPanel(title: "RESET?") {
                    GameText("This deletes all your stars, coins, unlocked levels and balls. This can't be undone.",
                             size: 17, color: Color(argb: 0xFFEAF8EE), maxLines: 4)
                    Spacer().frame(height: 18)
                    GlossButton("YES, RESET", {
                        g.progress.reset()
                        g.controller.selectBall(0)
                        confirmReset = false
                    }, color: .RED, height: 56, textSize: 22).fillMaxWidth()
                    Spacer().frame(height: 10)
                    GlossButton("CANCEL", { confirmReset = false }, color: .GRAY, height: 46, textSize: 18).fillMaxWidth(0.75)
                }
                .fillMaxWidth()
            }
        }
        .task { await g.reminders.refreshStatus() }
    }

    /// Android 1.1 "Contact us": an e-mail with the version in the subject and the device below the
    /// message. With no mail app, the address is copied instead.
    private func contactUs() {
        guard let url = Self.contactURL(version: version, device: Self.deviceLine()) else { return }
        UIApplication.shared.open(url) { ok in
            if !ok {
                UIPasteboard.general.string = Self.contactEmail
                showToast("Email address copied: \(Self.contactEmail)")
            }
        }
    }

    private func showToast(_ text: String) {
        toastId += 1
        let id = toastId
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if toastId == id { toast = nil } }
    }

    /// Caption under the Graphics choice (Android Settings).
    static func graphicsCaption(_ quality: Int) -> String {
        switch quality {
        case 1: return "Smoothest: no water reflections"
        case 2: return "Best looking: full reflections"
        default: return "Adjusts to keep the game smooth"
        }
    }

    /// `mailto:` link built like Android's: subject "Balls Adventure v<version> - Support",
    /// body "\n\n---\nDevice: <device>".
    static func contactURL(version: String, device: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func enc(_ t: String) -> String { t.addingPercentEncoding(withAllowedCharacters: allowed) ?? t }
        let subject = "Balls Adventure v\(version) - Support"
        let body = "\n\n---\nDevice: \(device)"
        return URL(string: "mailto:\(contactEmail)?subject=\(enc(subject))&body=\(enc(body))")
    }

    /// "Apple iPhone13,3, iOS 18.2" (Android: "MANUFACTURER MODEL, Android RELEASE").
    static func deviceLine() -> String {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
        return "Apple \(model), iOS \(UIDevice.current.systemVersion)"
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
                SectionLabel(label).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                GameText(display ?? "\(Int(value * 100))%", size: 16, color: GameColors.Sun).fixedSize()
            }
            GlossSlider(value, onChange)
        }
        .padding(.vertical, 4)
    }
}
