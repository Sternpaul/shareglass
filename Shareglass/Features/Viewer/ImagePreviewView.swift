import ImageIO
import SwiftUI

/// Simple full-screen image view: download, decode at screen size, pinch to zoom.
/// The swipe gallery comes in a later milestone.
struct ImagePreviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: FileItem
    let location: Location

    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    private static let maxBytes: Int64 = 400 * 1024 * 1024

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(zoomGesture.simultaneously(with: panGesture))
                    .onTapGesture(count: 2) { toggleZoom() }
                    .ignoresSafeArea()
            } else if let errorText {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                    Text(errorText).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .padding(32)
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .topLeading) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3.weight(.semibold))
                        .padding(12)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close")
                Text(item.name).font(.headline).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding()
        }
        .task { await load() }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { scale = max(1, committedScale * $0.magnification) }
            .onEnded { _ in
                committedScale = scale
                if scale == 1 { resetPan() }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(width: committedOffset.width + value.translation.width,
                                height: committedOffset.height + value.translation.height)
            }
            .onEnded { _ in committedOffset = offset }
    }

    private func toggleZoom() {
        withAnimation(.spring(duration: 0.3)) {
            if scale > 1 {
                scale = 1; committedScale = 1; resetPan()
            } else {
                scale = 2.5; committedScale = 2.5
            }
        }
    }

    private func resetPan() {
        offset = .zero
        committedOffset = .zero
    }

    private func load() async {
        guard let session = model.session else { return }
        guard item.size <= Self.maxBytes else {
            errorText = "This image is too large to preview (\(Formatting.size(item.size)))."
            return
        }
        do {
            let started = Date()
            let data = try await session.readAll(share: location.share, path: item.path)
            let seconds = Date().timeIntervalSince(started)
            Log.info("Loaded \(item.name): \(Formatting.size(Int64(data.count))) in \(String(format: "%.2f", seconds)) s")
            let decoded = await Task.detached(priority: .userInitiated) {
                ImageDecoder.downsample(data, maxPixelSize: 4096)
            }.value
            if let decoded {
                image = decoded
            } else {
                errorText = "This image format can't be shown yet."
                Log.error("ImageIO couldn't decode \(item.name)")
            }
        } catch {
            errorText = error.localizedDescription
        }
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
