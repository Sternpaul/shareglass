import Foundation

/// What kind of file something is, and therefore which viewer opens it.
enum FileKind: String, CaseIterable, Sendable {
    /// Plays in AVPlayer (hardware HDR, PiP, AirPlay); falls back to VLC if AVPlayer refuses.
    case nativeVideo
    /// Plays in VLC.
    case video
    /// Decoded with ImageIO.
    case image
    /// Camera RAW, decoded with ImageIO / CIRAWFilter.
    case rawImage
    /// Rendered in a web view (no native decoder).
    case vectorImage
    case audio
    case subtitle
    /// Shown with QuickLook.
    case document
    case other

    /// Lower-cased extensions per kind. Matching is case-insensitive.
    static let extensions: [FileKind: Set<String>] = [
        .nativeVideo: ["mp4", "m4v", "mov"],
        .video: [
            "mkv", "avi", "wmv", "flv", "webm", "ts", "m2ts", "mts", "mpg", "mpeg", "m2v",
            "vob", "ogv", "3gp", "3g2", "divx", "xvid", "rm", "rmvb", "asf", "f4v", "iso", "dv",
        ],
        .image: [
            "jpg", "jpeg", "jpe", "png", "heic", "heif", "gif", "webp", "bmp", "tif", "tiff",
            "ico", "avif", "jxl", "psd", "tga",
        ],
        .rawImage: ["dng", "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2", "raf", "orf", "rw2", "pef", "srw", "x3f", "3fr", "iiq"],
        .vectorImage: ["svg"],
        .audio: ["mp3", "flac", "m4a", "aac", "wav", "aiff", "aif", "ogg", "oga", "opus", "ape", "alac", "wma", "wv", "mka", "dsf", "dff"],
        .subtitle: ["srt", "ass", "ssa", "vtt", "sub", "idx", "sup"],
        .document: [
            "pdf", "txt", "md", "rtf", "csv", "json", "xml", "log", "nfo",
            "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
        ],
    ]

    private static let lookup: [String: FileKind] = {
        var map: [String: FileKind] = [:]
        for (kind, exts) in extensions {
            for ext in exts {
                precondition(map[ext] == nil, "Extension \(ext) is listed twice")
                map[ext] = kind
            }
        }
        return map
    }()

    init(fileName: String) {
        let ext = (fileName as NSString).pathExtension.lowercased()
        self = Self.lookup[ext] ?? .other
    }

    var isVideo: Bool { self == .nativeVideo || self == .video }
    var isImage: Bool { self == .image || self == .rawImage || self == .vectorImage }
    /// Shown in the swipe gallery together with other files of the folder.
    var isGalleryMedia: Bool { isVideo || isImage }
}

enum FileNameRules {
    /// Server clutter that is never shown in the browser.
    static let hiddenNames: Set<String> = [
        "@eaDir", "#recycle", "#snapshot", ".DS_Store", "Thumbs.db", "desktop.ini",
        "$RECYCLE.BIN", "System Volume Information", "lost+found",
    ]

    static func isHidden(_ name: String) -> Bool {
        name.hasPrefix(".") || hiddenNames.contains(name)
    }

    /// Finder-like order: "Episode 2" before "Episode 10", case-insensitive.
    static func naturalOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}
