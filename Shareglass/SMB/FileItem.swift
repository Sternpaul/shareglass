import Foundation

struct ShareInfo: Identifiable, Hashable, Sendable {
    let name: String
    let comment: String
    var id: String { name }
}

/// A file or folder on a share.
struct FileItem: Identifiable, Hashable, Sendable {
    let name: String
    /// Path inside the share, starting with "/".
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?

    var id: String { path }
    var kind: FileKind { isDirectory ? .other : FileKind(fileName: name) }
}

/// A folder in the browser: a share plus a path inside it.
struct Location: Hashable, Sendable {
    let share: String
    let path: String

    static func root(of share: String) -> Location { Location(share: share, path: "/") }

    var title: String {
        path == "/" ? share : (path as NSString).lastPathComponent
    }

    func appending(_ name: String) -> Location {
        Location(share: share, path: SMBPath.join(path, name))
    }
}

enum SMBPath {
    static func join(_ directory: String, _ name: String) -> String {
        directory.hasSuffix("/") ? directory + name : directory + "/" + name
    }

    /// smb://host/share/path, percent-encoded, without credentials (VLC gets them as options).
    static func url(host: String, share: String, path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "smb"
        components.host = host
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        components.path = "/" + share + (trimmed.isEmpty ? "" : "/" + trimmed)
        return components.url
    }
}
