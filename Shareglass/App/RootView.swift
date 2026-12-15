import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.session != nil, let config = model.config {
            BrowserRootView(config: config)
        } else {
            NavigationStack {
                ServerSetupView(existing: nil)
            }
        }
    }
}
