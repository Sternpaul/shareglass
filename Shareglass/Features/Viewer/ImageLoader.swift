import ImageIO
import UIKit

enum ImageLoadError: LocalizedError {
    case tooLarge(Int64)
    case unsupported

    var errorDescription: String? {
        switch self {
        case let .tooLarge(size): "This image is too large to preview (\(Formatting.size(size)))."
        case .unsupported: "This image format can't be shown."
        }
    }
}

/// Downloads and decodes images at screen size, caches them in memory, and shares
/// in-flight loads so prefetching and showing the same image don't download it twice.
actor ImageLoader {
    static let shared = ImageLoader()

    private static let maxFileBytes: Int64 = 400 * 1024 * 1024
    private static let maxPixelSize = 3000

    private nonisolated(unsafe) let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 300 * 1024 * 1024 // decoded bytes
        return cache
    }()

    private var inFlight: [String: Task<UIImage, Error>] = [:]

    nonisolated func cachedImage(for item: FileItem, in location: Location) -> UIImage? {
        cache.object(forKey: Self.key(item, location) as NSString)
    }

    func image(for item: FileItem, in location: Location, session: SMBSession) async throws -> UIImage {
        let key = Self.key(item, location)
        if let cached = cache.object(forKey: key as NSString) { return cached }
        if let task = inFlight[key] { return try await task.value }

        guard item.size <= Self.maxFileBytes else { throw ImageLoadError.tooLarge(item.size) }
        let task = Task { () throws -> UIImage in
            let started = Date()
            let data = try await session.readAll(share: location.share, path: item.path)
            let image = await Task.detached(priority: .userInitiated) {
                ImageDecoder.downsample(data, maxPixelSize: Self.maxPixelSize)
            }.value
            guard let image else {
                Log.error("ImageIO couldn't decode \(item.name)")
                throw ImageLoadError.unsupported
            }
            Log.info(String(format: "Image %@: %@ in %.2f s", item.name,
                            Formatting.size(Int64(data.count)), Date().timeIntervalSince(started)))
            return image
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let image = try await task.value
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
        return image
    }

    private static func key(_ item: FileItem, _ location: Location) -> String {
        "\(location.share)|\(item.path)|\(item.size)|\(item.modified?.timeIntervalSince1970 ?? 0)"
    }
}

enum ImageDecoder {
    /// Decodes at most `maxPixelSize` on the long side, with EXIF orientation applied.
    /// Works for everything ImageIO reads: JPEG, PNG, HEIC, WebP, AVIF, GIF (first frame), TIFF, RAW…
    static func downsample(_ data: Data, maxPixelSize: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
