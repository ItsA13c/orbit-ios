import SwiftUI

@main
struct OrbitApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(store.settings.theme.colorScheme)
        }
    }
}
