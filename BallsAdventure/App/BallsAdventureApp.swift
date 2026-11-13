import SwiftUI
import GameKit

/// App entry point (Android `BallsApp` Application + launcher `MainActivity`).
@main
struct BallsAdventureApp: App {
    @UIApplicationDelegateAdaptor(GameAppDelegate.self) private var appDelegate
    @State private var graph: AppGraph

    init() {
        // Android: screenOrientation="portrait".
        OrientationLock.shared.mask = .portrait
        FontRegistry.registerAll()
        BallsApp.onCreate()
        _graph = State(initialValue: AppGraph.shared)
    }

    var body: some Scene {
        WindowGroup {
            MainActivity(graph: graph)
        }
    }
}
