import SwiftUI

@main
struct OurverseApp: App {
    /// Owned by the App, which is created once per process. A view's `@State` initializer runs on every
    /// view re-init, and each extra AppModel would start its own shared controllers (duplicate publishes).
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
