import SwiftUI

struct BrowserRootView: View {
    @Environment(AppModel.self) private var model
    let config: ServerConfig
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.navigationPath) {
            Group {
                if config.share.isEmpty {
                    SharesView()
                } else {
                    FolderView(location: .root(of: config.share))
                }
            }
            .navigationDestination(for: Location.self) { location in
                FolderView(location: location)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }
}

struct SharesView: View {
    @Environment(AppModel.self) private var model
    @State private var shares: [ShareInfo] = []
    @State private var errorText: String?
    @State private var isLoading = true

    var body: some View {
        List(shares) { share in
            NavigationLink(value: Location.root(of: share.name)) {
                Label {
                    VStack(alignment: .leading) {
                        Text(share.name)
                        if !share.comment.isEmpty {
                            Text(share.comment).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "externaldrive.connected.to.line.below")
                }
            }
        }
        .overlay { LoadStateOverlay(isLoading: isLoading && shares.isEmpty, errorText: errorText, isEmpty: shares.isEmpty, retry: load) }
        .navigationTitle("Shares")
        .refreshable { await load() }
        .task { if shares.isEmpty { await load() } }
    }

    private func load() async {
        guard let session = model.session else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            shares = try await session.listShares()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Spinner, error with retry, or empty message over a list.
struct LoadStateOverlay: View {
    let isLoading: Bool
    let errorText: String?
    let isEmpty: Bool
    var emptyText = "Nothing here"
    let retry: () async -> Void

    var body: some View {
        if isLoading {
            ProgressView()
        } else if let errorText {
            ContentUnavailableView {
                Label("Can't load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(errorText)
            } actions: {
                Button("Try Again") { Task { await retry() } }
                    .buttonStyle(.borderedProminent)
            }
        } else if isEmpty {
            ContentUnavailableView(emptyText, systemImage: "folder")
        }
    }
}
