import CryptoKit
import MobileVLCKit
import UIKit

/// Small previews for the folder views: photos are decoded at thumbnail size, videos get a
/// frame from VLC. Kept in memory and on disk (Caches, which iOS may clear), so a folder
/// only has to be previewed once.
actor ThumbnailLoader {
    static let shared = ThumbnailLoader()

    static let maxPixelSize = 512
    private static let maxImageBytes: Int64 = 60 * 1024 * 1024

    private nonisolated(unsafe) let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 80 * 1024 * 1024 // decoded bytes
        return cache
    }()

    /// Files that couldn't be previewed this session; not retried while scrolling.
    private var failed: Set<String> = []
    private let imageGate = AsyncGate(limit: 4)
    private let videoGate = AsyncGate(limit: 2)
    private let directory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = caches.appendingPathComponent("thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func supports(_ item: FileItem) -> Bool {
        !item.isDirectory && (item.kind == .image || item.kind == .rawImage || item.kind.isVideo)
    }

    nonisolated func cached(for item: FileItem, in location: Location) -> UIImage? {
        memory.object(forKey: Self.key(item, location) as NSString)
    }

    func thumbnail(for item: FileItem, in location: Location, session: SMBSession) async -> UIImage? {
        guard Self.supports(item) else { return nil }
        let key = Self.key(item, location)
        if let image = memory.object(forKey: key as NSString) { return image }
        if failed.contains(key) { return nil }

        let file = directory.appendingPathComponent(Self.fileName(for: key))
        if let image = await Self.readDisk(file) {
            store(image, key: key)
            return image
        }

        // Few at a time, so the visible files load first and the server isn't flooded.
        let gate = item.kind.isVideo ? videoGate : imageGate
        await gate.acquire()
        if Task.isCancelled { // scrolled away while waiting
            await gate.release()
            return nil
        }
        let started = Date()
        let image = item.kind.isVideo
            ? await videoThumbnail(item, location, session)
            : await imageThumbnail(item, location, session)
        await gate.release()

        guard let image else {
            if !Task.isCancelled {
                failed.insert(key)
                Log.info("No preview for \(item.name)")
            }
            return nil
        }
        Log.info(String(format: "Preview %@ in %.2f s", item.name, Date().timeIntervalSince(started)))
        store(image, key: key)
        Task.detached(priority: .background) {
            if let data = image.jpegData(compressionQuality: 0.8) { try? data.write(to: file, options: .atomic) }
        }
        return image
    }

    // MARK: Private

    private func store(_ image: UIImage, key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memory.setObject(image, forKey: key as NSString, cost: cost)
    }

    private func imageThumbnail(_ item: FileItem, _ location: Location, _ session: SMBSession) async -> UIImage? {
        guard item.size <= Self.maxImageBytes else { return nil }
        do {
            let data = try await session.readAll(share: location.share, path: item.path)
            return await Task.detached(priority: .utility) {
                ImageDecoder.downsample(data, maxPixelSize: Self.maxPixelSize)
            }.value
        } catch {
            return nil
        }
    }

    private func videoThumbnail(_ item: FileItem, _ location: Location, _ session: SMBSession) async -> UIImage? {
        do {
            let url = try await session.streamURL(share: location.share, path: item.path)
            let credentials = await session.credentials
            return await VideoThumbnailJob.run(url: url, user: credentials.user,
                                               password: credentials.password, domain: credentials.domain)
        } catch {
            return nil
        }
    }

    private static func readDisk(_ file: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            UIImage(contentsOfFile: file.path)?.preparingForDisplay()
        }.value
    }

    private static func key(_ item: FileItem, _ location: Location) -> String {
        "\(location.share)|\(item.path)|\(item.size)|\(item.modified?.timeIntervalSince1970 ?? 0)"
    }

    private static func fileName(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }
}

/// Limits how many previews are made at once.
actor AsyncGate {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        available = limit
    }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            available += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// One frame of a video via VLC's thumbnailer, which streams just enough of the file.
private final class VideoThumbnailJob: NSObject, VLCMediaThumbnailerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UIImage?, Never>?
    private var thumbnailer: VLCMediaThumbnailer?

    @MainActor
    static func run(url: URL, user: String, password: String, domain: String) async -> UIImage? {
        let job = VideoThumbnailJob()
        return await withCheckedContinuation { continuation in
            job.continuation = continuation
            let media = VLCMedia(url: url)
            var options: [String: Any] = ["network-caching": 1000]
            if !user.isEmpty {
                options["smb-user"] = user
                options["smb-pwd"] = password
            }
            if !domain.isEmpty { options["smb-domain"] = domain }
            media.addOptions(options)

            let thumbnailer = VLCMediaThumbnailer(media: media, andDelegate: job)
            thumbnailer.thumbnailWidth = 480
            thumbnailer.thumbnailHeight = 0 // keep the video's aspect ratio
            thumbnailer.snapshotPosition = 0.2
            job.thumbnailer = thumbnailer
            thumbnailer.fetchThumbnail()

            // VLC has its own timeout; this is a safety net so a page never waits forever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { job.finish(nil) }
        }
    }

    private func finish(_ image: UIImage?) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        guard let continuation else { return }
        continuation.resume(returning: image)
        DispatchQueue.main.async { self.thumbnailer = nil }
    }

    func mediaThumbnailerDidTimeOut(_ mediaThumbnailer: VLCMediaThumbnailer) {
        finish(nil)
    }

    func mediaThumbnailer(_ mediaThumbnailer: VLCMediaThumbnailer, didFinishThumbnail thumbnail: CGImage) {
        finish(UIImage(cgImage: thumbnail))
    }
}
