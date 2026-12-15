import SwiftUI

/// Milestone 0 home screen: proves the app installs and both libraries work on the device.
/// It is replaced by the real browser in milestone 1.
struct RootView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink("Test SMB connection") { SMBLabView() }
                    NavigationLink("Test VLC playback") { VLCLabView() }
                } header: {
                    Text("Lab")
                } footer: {
                    Text("Temporary screens for checking the setup on a real device.")
                }

                Section("About") {
                    LabeledContent("App version", value: AppInfo.versionString)
                    LabeledContent("VLCKit", value: AppInfo.vlcVersion)
                    LabeledContent("SMB library", value: "AMSMB2 (libsmb2)")
                }
            }
            .navigationTitle("Shareglass")
        }
    }
}

#Preview {
    RootView()
}
