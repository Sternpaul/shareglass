import SwiftUI

/// What "Play Random Here" picks from.
enum RandomFilter: String, CaseIterable, Identifiable {
    case all, videos, photos
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "Photos & Videos"
        case .videos: "Videos Only"
        case .photos: "Photos Only"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.stack"
        case .videos: "film"
        case .photos: "photo"
        }
    }

    var noun: String {
        switch self {
        case .all: "photos or videos"
        case .videos: "videos"
        case .photos: "photos"
        }
    }

    func includes(_ item: FileItem) -> Bool {
        guard !item.isDirectory else { return false }
        let isPhoto = item.kind == .image || item.kind == .rawImage
        switch self {
        case .all: return isPhoto || item.kind.isVideo
        case .videos: return item.kind.isVideo
        case .photos: return isPhoto
        }
    }
}

/// An endless shuffle over a folder and all its subfolders. Folders are scanned in random
/// order in the background; every file is shown once before the deck is reshuffled.
@MainActor
@Observable
final class RandomFeed {
    let root: Location
    let filter: RandomFilter
    private(set) var gallery: GalleryState?
    private(set) var foundCount = 0
    private(set) var isScanning = true

    @ObservationIgnored private var pool: [FileItem] = []
    @ObservationIgnored private var deck: [FileItem] = []
    @ObservationIgnored private var lastDrawn: FileItem?

    private static let maxFolders = 50_000
    private static let batch = 20
    private static let lookahead = 10

    init(root: Location, filter: RandomFilter) {
        self.root = root
        self.filter = filter
    }

    func run(session: SMBSession) async {
        let started = Date()
        var frontier = [root]
        var scanned = 0
        while !frontier.isEmpty, !Task.isCancelled, scanned < Self.maxFolders {
            // Random folder next, so the first files shown aren't all from one place.
            frontier.swapAt(Int.random(in: frontier.indices), frontier.count - 1)
            let folder = frontier.removeLast()
            scanned += 1
            do {
                var found: [FileItem] = []
                for item in try await session.listDirectory(folder) where !FileNameRules.isHidden(item.name) {
                    if item.isDirectory {
                        frontier.append(folder.appending(item.name))
                    } else if filter.includes(item) {
                        found.append(item)
                    }
                }
                add(found)
            } catch is CancellationError {
                break
            } catch {
                Log.error("Shuffle: listing \(folder.path) failed: \(error.localizedDescription)")
            }
            // Start once there's a decent mix, or after a moment in big trees.
            if gallery == nil, foundCount > 0,
               foundCount >= 300 || Date().timeIntervalSince(started) > 1.5 {
                startGallery()
            }
        }
        isScanning = false
        if gallery == nil, foundCount > 0, !Task.isCancelled { startGallery() }
        Log.info("Shuffle: \(foundCount) \(filter.noun) in \(scanned) folders")
    }

    private func add(_ items: [FileItem]) {
        guard !items.isEmpty else { return }
        pool.append(contentsOf: items)
        for item in items {
            deck.append(item)
            deck.swapAt(Int.random(in: deck.indices), deck.count - 1)
        }
        foundCount = pool.count
        gallery?.shuffleCount = foundCount
        topUp()
    }

    private func startGallery() {
        let state = GalleryState(items: draw(Self.batch), currentIndex: 0)
        state.shuffleCount = foundCount
        state.onIndexChanged = { [weak self] _ in self?.topUp() }
        gallery = state
    }

    /// Keeps enough files queued ahead of the current page.
    private func topUp() {
        guard let gallery else { return }
        while gallery.items.count - gallery.currentIndex <= Self.lookahead {
            let next = draw(Self.batch)
            if next.isEmpty { return }
            gallery.append(next)
        }
    }

    private func draw(_ count: Int) -> [FileItem] {
        var drawn: [FileItem] = []
        for _ in 0..<count {
            if deck.isEmpty {
                deck = pool.shuffled()
                // No file twice in a row across a reshuffle.
                if deck.count > 1, deck.last?.id == lastDrawn?.id { deck.swapAt(0, deck.count - 1) }
            }
            guard let next = deck.popLast() else { break }
            drawn.append(next)
            lastDrawn = next
        }
        return drawn
    }
}

/// Shown for "Play Random Here": a short search, then the gallery in shuffle mode.
struct RandomGalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let location: Location
    @State private var feed: RandomFeed

    init(location: Location, filter: RandomFilter) {
        self.location = location
        _feed = State(initialValue: RandomFeed(root: location, filter: filter))
    }

    var body: some View {
        Group {
            if let gallery = feed.gallery {
                GalleryView(state: gallery, location: location)
            } else {
                searching
            }
        }
        .task {
            guard let session = model.session else { return }
            await feed.run(session: session)
        }
    }

    private var searching: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                if feed.isScanning {
                    ProgressView().tint(.white).scaleEffect(1.3)
                    Text("Finding \(feed.filter.noun)…")
                    if feed.foundCount > 0 {
                        Text("\(feed.foundCount) found").font(.caption).foregroundStyle(.white.opacity(0.7))
                    }
                } else {
                    Image(systemName: "questionmark.folder").font(.largeTitle)
                    Text("No \(feed.filter.noun) in this folder or its subfolders.")
                        .multilineTextAlignment(.center)
                }
                Button("Close") { dismiss() }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .padding(.top, 8)
            }
            .foregroundStyle(.white)
            .padding(32)
        }
    }
}
