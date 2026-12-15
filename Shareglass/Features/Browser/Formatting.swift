import Foundation
import SwiftUI

enum Formatting {
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    static func duration(milliseconds: Int) -> String {
        let total = max(0, milliseconds / 1000)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

extension FileKind {
    var symbol: String {
        switch self {
        case .nativeVideo, .video: "film"
        case .image, .rawImage, .vectorImage: "photo"
        case .audio: "music.note"
        case .subtitle: "captions.bubble"
        case .document: "doc.text"
        case .other: "doc"
        }
    }

    var tint: Color {
        switch self {
        case .nativeVideo, .video: .purple
        case .image, .rawImage, .vectorImage: .orange
        case .audio: .pink
        case .subtitle: .teal
        case .document: .blue
        case .other: .gray
        }
    }
}
