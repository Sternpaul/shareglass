import SwiftUI

@main
struct ShareglassApp: App {
    @State private var model = AppModel()

    init() {
        Log.info("Launch \(AppInfo.versionString)")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
