import SwiftUI
import GameKit

/// Android `MainActivity`: full-screen immersive chrome, screen kept on, and the pause/resume
/// lifecycle (game pause signal, renderer, sound and music).
struct MainActivity: View {
    let graph: AppGraph
    @Environment(\.scenePhase) private var scenePhase
    @State private var suspended = false

    var body: some View {
        AppRoot()
            .environment(graph)
            // Android hides the system bars (immersive, transient bars on swipe).
            .gameChrome(deferEdges: .all)
            .onAppear {
                // FLAG_KEEP_SCREEN_ON
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active: onResume()
                case .inactive, .background: onPause()
                @unknown default: break
                }
            }
    }

    private func onResume() {
        guard suspended else { return }
        suspended = false
        UIApplication.shared.isIdleTimerDisabled = true
        graph.sound.resume()
        graph.music.onResume()
    }

    private func onPause() {
        guard !suspended else { return }
        suspended = true
        graph.pauseSignal += 1
        graph.controller.pause()
        graph.sound.suspend()
        graph.music.onPause()
    }
}
