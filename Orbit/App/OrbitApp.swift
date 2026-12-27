import SwiftUI

@main
struct OrbitApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(store.prefs.theme.colorScheme)
                .onChange(of: scenePhase) { _, phase in
                    store.handleScenePhase(phase)
                }
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
        }
    }
}
