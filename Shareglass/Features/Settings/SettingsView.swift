import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showEdit = false
    @State private var confirmRemove = false
    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                if let config = model.config {
                    Section("Server") {
                        LabeledContent("Address", value: config.primaryHost)
                        if !config.fallbackHost.isEmpty {
                            LabeledContent("Second address", value: config.fallbackHost)
                        }
                        LabeledContent("User", value: config.username.isEmpty ? "Guest" : config.username)
                        LabeledContent("Opens", value: config.share.isEmpty ? "All shares" : config.share)
                        Button("Edit Server") { showEdit = true }
                        Button("Remove Server", role: .destructive) { confirmRemove = true }
                    }
                }

                Section {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text(isTesting ? "Testing…" : "Test connection")
                            if isTesting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isTesting)
                    if let testResult { Text(testResult).font(.callout) }
                    NavigationLink("Logs") { LogView() }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("The test reconnects from scratch, trying the addresses in order.")
                }

                Section("About") {
                    LabeledContent("Version", value: AppInfo.versionString)
                    LabeledContent("VLCKit", value: AppInfo.vlcVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showEdit) {
                NavigationStack {
                    ServerSetupView(existing: model.config, isSheet: true)
                }
            }
            .confirmationDialog("Remove this server?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove Server", role: .destructive) {
                    model.forgetServer()
                    dismiss()
                }
            } message: {
                Text("The address and password are deleted from this device.")
            }
        }
    }

    private func testConnection() async {
        guard let session = model.session else { return }
        isTesting = true
        defer { isTesting = false }
        await session.reset(reason: "connection test")
        let started = Date()
        do {
            let shares = try await session.listShares()
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let host = await session.connectedHost ?? "?"
            testResult = "OK via \(host) in \(ms) ms, \(shares.count) share(s)."
        } catch {
            testResult = error.localizedDescription
        }
        Log.info("Connection test: \(testResult ?? "")")
    }
}

struct LogView: View {
    @State private var text = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.isEmpty ? "No log entries." : text)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                Color.clear.frame(height: 1).id("bottom")
            }
            .onAppear {
                reload()
                proxy.scrollTo("bottom")
            }
        }
        .navigationTitle("Logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: Log.store.fileURL)
                Menu {
                    Button("Reload") { reload() }
                    Button("Clear Logs", role: .destructive) {
                        Log.store.clear()
                        reload()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }

    private func reload() {
        // Only the newest part; a huge Text is slow.
        let all = Log.store.read()
        text = String(all.suffix(60_000))
    }
}
