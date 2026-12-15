import Foundation
import OSLog

/// App log. Goes to OSLog and to a small file that can be viewed and shared in Settings → Logs.
/// Never log passwords.
enum Log {
    private static let logger = Logger(subsystem: "app.shareglass", category: "app")
    static let store = LogStore()

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        store.append("INFO  \(message)")
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        store.append("ERROR \(message)")
    }
}

final class LogStore: @unchecked Sendable {
    let fileURL: URL
    private let queue = DispatchQueue(label: "app.shareglass.log")
    private let maxBytes = 512 * 1024
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        fileURL = caches.appendingPathComponent("shareglass.log")
    }

    func append(_ line: String) {
        let stamped = "\(formatter.string(from: Date())) \(line)\n"
        queue.async { [fileURL, maxBytes] in
            let data = Data(stamped.utf8)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL)
            }
            // Keep the newest half when the file gets too big.
            if let size = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int,
               size > maxBytes,
               let all = try? Data(contentsOf: fileURL)
            {
                try? all.suffix(maxBytes / 2).write(to: fileURL)
            }
        }
    }

    func read() -> String {
        queue.sync { (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "" }
    }

    func clear() {
        queue.sync { try? FileManager.default.removeItem(at: fileURL) }
    }
}
