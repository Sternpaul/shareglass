import SwiftUI

/// Enter the server, test it, pick the start share, save.
struct ServerSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// When editing, the existing values; nil on first launch.
    let existing: ServerConfig?
    var isSheet = false

    @State private var primaryHost = ""
    @State private var fallbackHost = ""
    @State private var username = ""
    @State private var password = ""
    @State private var domain = ""

    @State private var isTesting = false
    @State private var errorText: String?
    @State private var shares: [ShareInfo]?
    @State private var reachedVia: String?

    var body: some View {
        Form {
            Section {
                TextField("Address, e.g. 192.168.1.10", text: $primaryHost)
                    .addressField()
                TextField("Second address (optional)", text: $fallbackHost)
                    .addressField()
            } header: {
                Text("Server")
            } footer: {
                Text("The second address is tried when the first doesn't answer, for example the server's address over a VPN.")
            }

            Section("Login") {
                TextField("User (empty for guest)", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                SecureField("Password", text: $password)
                    .textContentType(.password)
                TextField("Domain / workgroup (usually empty)", text: $domain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Text(isTesting ? "Connecting…" : "Connect")
                        if isTesting { Spacer(); ProgressView() }
                    }
                }
                .disabled(primaryHost.trimmingCharacters(in: .whitespaces).isEmpty || isTesting)
            } footer: {
                if let errorText {
                    Text(errorText).foregroundStyle(.red)
                }
            }

            if let shares {
                Section {
                    Button("Show all shares") { save(share: "") }
                    ForEach(shares) { share in
                        Button {
                            save(share: share.name)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(share.name)
                                if !share.comment.isEmpty {
                                    Text(share.comment).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Open at launch")
                } footer: {
                    if let reachedVia { Text("Connected via \(reachedVia).") }
                }
            }
        }
        .navigationTitle(existing == nil ? "Add Server" : "Edit Server")
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear(perform: fillExisting)
    }

    private var draft: ServerConfig {
        ServerConfig(
            primaryHost: primaryHost.trimmingCharacters(in: .whitespaces),
            fallbackHost: fallbackHost.trimmingCharacters(in: .whitespaces),
            username: username.trimmingCharacters(in: .whitespaces),
            domain: domain.trimmingCharacters(in: .whitespaces),
            share: ""
        )
    }

    private func fillExisting() {
        guard let existing, primaryHost.isEmpty else { return }
        primaryHost = existing.primaryHost
        fallbackHost = existing.fallbackHost
        username = existing.username
        domain = existing.domain
        password = ServerStore.load()?.1 ?? ""
    }

    private func test() async {
        isTesting = true
        errorText = nil
        shares = nil
        defer { isTesting = false }
        let session = SMBSession(config: draft, password: password)
        do {
            let found = try await session.listShares()
            reachedVia = await session.connectedHost
            shares = found
            if found.isEmpty { errorText = "Connected, but the server lists no shares for this user." }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save(share: String) {
        var config = draft
        config.share = share
        model.save(config, password: password)
        if isSheet { dismiss() }
    }
}

private extension View {
    func addressField() -> some View {
        textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
    }
}
