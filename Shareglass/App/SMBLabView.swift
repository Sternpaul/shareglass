import AMSMB2
import SwiftUI

/// Connects to an SMB server and lists its shares and the root of the first share.
struct SMBLabView: View {
    @AppStorage("lab.host") private var host = ""
    @AppStorage("lab.user") private var user = ""
    @State private var password = ""
    @State private var status = ""
    @State private var lines: [String] = []
    @State private var isRunning = false

    var body: some View {
        Form {
            Section("Server") {
                TextField("Host or IP (e.g. 192.168.1.10)", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("User", text: $user)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                Button(isRunning ? "Connecting…" : "Connect and list shares") {
                    Task { await run() }
                }
                .disabled(host.isEmpty || isRunning)
            }
            if !status.isEmpty {
                Section("Result") {
                    Text(status).font(.callout)
                    ForEach(lines, id: \.self) { Text($0).font(.callout.monospaced()) }
                }
            }
        }
        .navigationTitle("SMB test")
    }

    private func run() async {
        isRunning = true
        defer { isRunning = false }
        lines = []
        guard let url = URL(string: "smb://\(host.trimmingCharacters(in: .whitespaces))") else {
            status = "Invalid host."
            return
        }
        let credential = URLCredential(user: user, password: password, persistence: .forSession)
        guard let manager = SMB2Manager(url: url, credential: credential) else {
            status = "Could not create SMB client."
            return
        }
        let started = Date()
        do {
            let shares = try await manager.listShares()
            status = "Connected in \(Int(Date().timeIntervalSince(started) * 1000)) ms. \(shares.count) share(s):"
            lines = shares.map { $0.comment.isEmpty ? $0.name : "\($0.name) – \($0.comment)" }

            if let first = shares.first {
                try await manager.connectShare(name: first.name)
                let items = try await manager.contentsOfDirectory(atPath: "/")
                lines.append("")
                lines.append("/\(first.name): \(items.count) item(s)")
                lines += items.prefix(20).compactMap { $0[.nameKey] as? String }
                try? await manager.disconnectShare()
            }
        } catch {
            status = "Failed: \(error.localizedDescription)"
        }
    }
}
