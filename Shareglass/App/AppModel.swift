import Foundation
import Network
import Observation

@MainActor
@Observable
final class AppModel {
    private(set) var config: ServerConfig?
    private(set) var session: SMBSession?
    var navigationPath: [Location] = []

    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var lastPathDescription: String?

    init() {
        if let stored = ServerStore.load() {
            config = stored.0
            session = SMBSession(config: stored.0, password: stored.1)
        }
        startNetworkMonitor()
    }

    func save(_ config: ServerConfig, password: String) {
        ServerStore.save(config, password: password)
        self.config = config
        session = SMBSession(config: config, password: password)
        navigationPath = []
        Log.info("Server saved (\(config.hosts.count) address(es), share: \(config.share.isEmpty ? "all" : config.share))")
    }

    func forgetServer() {
        ServerStore.delete()
        config = nil
        session = nil
        navigationPath = []
        Log.info("Server removed")
    }

    /// Wi-Fi ↔ cellular or VPN on/off: drop the connection so the next request picks the right address.
    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let description = "\(path.status) \(path.availableInterfaces.map(\.name).sorted())"
            Task { @MainActor in
                guard let self else { return }
                defer { self.lastPathDescription = description }
                guard let previous = self.lastPathDescription, previous != description else { return }
                Log.info("Network changed: \(description)")
                await self.session?.reset(reason: "network changed")
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "app.shareglass.network"))
    }
}
