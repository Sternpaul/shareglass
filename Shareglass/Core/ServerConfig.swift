import Foundation

/// The one saved server. The password lives in the Keychain, not here.
struct ServerConfig: Codable, Equatable, Sendable {
    /// Tried first, e.g. the address on the local network.
    var primaryHost: String
    /// Optional second address, e.g. the server's address over a VPN.
    var fallbackHost: String = ""
    var username: String = ""
    var domain: String = ""
    /// Share to open at launch. Empty = show the list of shares.
    var share: String = ""

    /// Addresses to try, trimmed, without blanks or duplicates, in order.
    var hosts: [String] {
        var seen = Set<String>()
        return [primaryHost, fallbackHost]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    static let keychainAccount = "default"
}

enum ServerStore {
    private static let key = "server.config"

    static func load() -> (ServerConfig, String)? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let config = try? JSONDecoder().decode(ServerConfig.self, from: data)
        else { return nil }
        return (config, Keychain.password(account: ServerConfig.keychainAccount) ?? "")
    }

    static func save(_ config: ServerConfig, password: String) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
        Keychain.setPassword(password, account: ServerConfig.keychainAccount)
    }

    static func delete() {
        UserDefaults.standard.removeObject(forKey: key)
        Keychain.deletePassword(account: ServerConfig.keychainAccount)
    }
}
