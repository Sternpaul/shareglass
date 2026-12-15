import AMSMB2
import Foundation

enum SMBError: LocalizedError {
    case noAddress
    case unreachable([String])

    var errorDescription: String? {
        switch self {
        case .noAddress:
            return "No server address configured."
        case let .unreachable(details):
            return "Couldn't reach the server.\n" + details.joined(separator: "\n")
        }
    }
}

/// One connection to the server. Tries the last address that worked first, then the
/// others, and reconnects once if an operation fails on a dropped connection.
actor SMBSession {
    let config: ServerConfig
    private let password: String

    /// Short timeout while probing addresses, longer once connected.
    private let probeTimeout: TimeInterval = 3
    private let operationTimeout: TimeInterval = 30

    private var manager: SMB2Manager?
    private var managerShare: String?
    private var connecting: (share: String, task: Task<(SMB2Manager, String), Error>)?
    private(set) var connectedHost: String?
    private var lastGoodHost: String?

    init(config: ServerConfig, password: String) {
        self.config = config
        self.password = password
    }

    var credentials: (user: String, password: String, domain: String) {
        (config.username, password, config.domain)
    }

    // MARK: Public API

    func listShares() async throws -> [ShareInfo] {
        let (shares, host) = try await withHostFallback { manager in
            try await manager.listShares()
        }
        connectedHost = host
        return shares
            .filter { !$0.name.hasSuffix("$") }
            .map { ShareInfo(name: $0.name, comment: $0.comment) }
            .sorted { FileNameRules.naturalOrder($0.name, $1.name) }
    }

    func listDirectory(_ location: Location) async throws -> [FileItem] {
        try await withReconnect(share: location.share) { manager in
            let entries = try await manager.contentsOfDirectory(atPath: location.path)
            return entries.compactMap { entry -> FileItem? in
                guard let name = entry[.nameKey] as? String else { return nil }
                return FileItem(
                    name: name,
                    path: SMBPath.join(location.path, name),
                    isDirectory: (entry[.isDirectoryKey] as? NSNumber)?.boolValue ?? false,
                    size: (entry[.fileSizeKey] as? NSNumber)?.int64Value ?? 0,
                    modified: entry[.contentModificationDateKey] as? Date
                )
            }
        }
    }

    func read(share: String, path: String, range: Range<UInt64>) async throws -> Data {
        try await withReconnect(share: share) { manager in
            try await manager.contents(atPath: path, range: range)
        }
    }

    func readAll(share: String, path: String) async throws -> Data {
        try await withReconnect(share: share) { manager in
            try await manager.contents(atPath: path, range: Range<UInt64>?.none)
        }
    }

    /// URL for VLC. Connects first so the address that works is known.
    func streamURL(share: String, path: String) async throws -> URL {
        _ = try await managerConnected(to: share)
        guard let host = connectedHost, let url = SMBPath.url(host: host, share: share, path: path) else {
            throw SMBError.noAddress
        }
        return url
    }

    /// Drops the connection; the next operation reconnects, starting with the primary address.
    func reset(reason: String) async {
        if manager != nil { Log.info("Resetting connection: \(reason)") }
        let old = manager
        manager = nil
        managerShare = nil
        connecting = nil
        connectedHost = nil
        lastGoodHost = nil
        if let old { try? await old.disconnectShare(gracefully: false) }
    }

    // MARK: Connection handling

    private func withReconnect<T>(share: String, _ operation: (SMB2Manager) async throws -> T) async throws -> T {
        let manager = try await managerConnected(to: share)
        do {
            return try await operation(manager)
        } catch {
            Log.error("SMB operation failed (\(error.localizedDescription)); reconnecting once")
            await reset(reason: "operation failed")
            let fresh = try await managerConnected(to: share)
            return try await operation(fresh)
        }
    }

    private func managerConnected(to share: String) async throws -> SMB2Manager {
        if let manager, managerShare == share { return manager }
        if let connecting, connecting.share == share {
            return try await connecting.task.value.0
        }

        let old = manager
        manager = nil
        managerShare = nil

        let hosts = orderedHosts()
        let config = config
        let password = password
        let probeTimeout = probeTimeout
        let operationTimeout = operationTimeout
        let task = Task { () throws -> (SMB2Manager, String) in
            old?.disconnectShare(gracefully: false, completionHandler: nil) // fire and forget
            var failures: [String] = []
            for host in hosts {
                guard let manager = Self.makeManager(host: host, config: config, password: password) else {
                    failures.append("\(host): invalid address")
                    continue
                }
                manager.timeout = probeTimeout
                let started = Date()
                do {
                    try await manager.connectShare(name: share)
                    manager.timeout = operationTimeout
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    Log.info("Connected to share \(share) via \(host) in \(ms) ms")
                    return (manager, host)
                } catch {
                    Log.error("Connecting to \(host) failed: \(error.localizedDescription)")
                    failures.append("\(host): \(error.localizedDescription)")
                }
            }
            throw hosts.isEmpty ? SMBError.noAddress : SMBError.unreachable(failures)
        }
        connecting = (share, task)

        do {
            let (manager, host) = try await task.value
            if connecting?.share == share { connecting = nil }
            self.manager = manager
            managerShare = share
            connectedHost = host
            lastGoodHost = host
            return manager
        } catch {
            if connecting?.share == share { connecting = nil }
            throw error
        }
    }

    /// Runs a server-level operation (no share), trying each address in turn.
    private func withHostFallback<T>(_ operation: (SMB2Manager) async throws -> T) async throws -> (T, String) {
        var failures: [String] = []
        let hosts = orderedHosts()
        for host in hosts {
            guard let manager = Self.makeManager(host: host, config: config, password: password) else {
                failures.append("\(host): invalid address")
                continue
            }
            manager.timeout = probeTimeout
            do {
                let result = try await operation(manager)
                lastGoodHost = host
                Log.info("Server reachable via \(host)")
                return (result, host)
            } catch {
                Log.error("\(host) failed: \(error.localizedDescription)")
                failures.append("\(host): \(error.localizedDescription)")
            }
        }
        throw hosts.isEmpty ? SMBError.noAddress : SMBError.unreachable(failures)
    }

    private func orderedHosts() -> [String] {
        var hosts = config.hosts
        if let lastGoodHost, let index = hosts.firstIndex(of: lastGoodHost) {
            hosts.remove(at: index)
            hosts.insert(lastGoodHost, at: 0)
        }
        return hosts
    }

    private static func makeManager(host: String, config: ServerConfig, password: String) -> SMB2Manager? {
        guard let url = URL(string: "smb://\(host)") else { return nil }
        let credential = config.username.isEmpty
            ? nil
            : URLCredential(user: config.username, password: password, persistence: .forSession)
        return SMB2Manager(url: url, domain: config.domain, credential: credential)
    }
}
