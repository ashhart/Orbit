import SwiftUI

@main struct OrbitApp: App {
    @UIApplicationDelegateAdaptor(OrbitDelegate.self) private var delegate
    @State private var library = Library()
    init() { WatchBridge.shared.start() }

    var body: some Scene {
        WindowGroup(for: QuickConnect.self) { request in
            HomeView(library: library, windowRequest: request)
                .environment(library.previews)
                .defaultAppStorage(library.defaults)
        }
    }
}
