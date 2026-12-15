import AVFoundation
import SwiftUI

/// Full-screen pager over the photos and videos of a folder. Swipe left/right to move.
struct GalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let items: [FileItem]
    let location: Location
    private let startID: String

    @State private var currentID: String?
    @State private var chromeVisible = true
    @State private var zoomedID: String?

    init(items: [FileItem], startAt item: FileItem, location: Location) {
        self.items = items
        self.location = location
        startID = item.id
        _currentID = State(initialValue: item.id)
    }

    private var currentIndex: Int? { items.firstIndex { $0.id == currentID } }
    private var currentItem: FileItem? { currentIndex.map { items[$0] } }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(items) { item in
                            page(for: item)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .id(item.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $currentID)
                .scrollIndicators(.hidden)
                .scrollDisabled(zoomedID != nil)
                .onAppear { proxy.scrollTo(startID) }
                .onChange(of: geometry.size) {
                    // Keep the same page after rotation.
                    if let currentID { proxy.scrollTo(currentID) }
                }
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            if chromeVisible { topBar.transition(.opacity) }
        }
        .statusBarHidden(!chromeVisible)
        .onAppear(perform: activateAudio)
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: currentID) {
            zoomedID = nil
            prefetchNeighbors()
        }
        .task { prefetchNeighbors() }
    }

    @ViewBuilder
    private func page(for item: FileItem) -> some View {
        let isCurrent = item.id == currentID
        if item.kind.isVideo || item.kind == .audio {
            VideoPage(item: item, location: location, isCurrent: isCurrent, chromeVisible: $chromeVisible)
        } else {
            ImagePage(item: item, location: location, isCurrent: isCurrent,
                      chromeVisible: $chromeVisible, zoomedID: $zoomedID)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .padding(12)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 2) {
                Text(currentItem?.name ?? "")
                    .font(.headline)
                    .lineLimit(1)
                if let currentIndex, items.count > 1 {
                    Text("\(currentIndex + 1) of \(items.count)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.top, 8)
        .background(
            LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private func activateAudio() {
        UIApplication.shared.isIdleTimerDisabled = true
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Log.error("Audio session: \(error.localizedDescription)")
        }
    }

    private func prefetchNeighbors() {
        guard let session = model.session, let index = currentIndex else { return }
        for neighbor in [index + 1, index - 1, index + 2] where items.indices.contains(neighbor) {
            let item = items[neighbor]
            guard item.kind.isImage else { continue }
            Task(priority: .utility) {
                _ = try? await ImageLoader.shared.image(for: item, in: location, session: session)
            }
        }
    }
}

/// One photo: loads at screen size, pinch or double-tap to zoom, drag to pan while zoomed.
struct ImagePage: View {
    @Environment(AppModel.self) private var model
    let item: FileItem
    let location: Location
    let isCurrent: Bool
    @Binding var chromeVisible: Bool
    @Binding var zoomedID: String?

    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { toggleZoom() }
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chromeVisible.toggle() } }
        .simultaneousGesture(zoomGesture)
        // Panning only while zoomed, so the pager can swipe otherwise.
        .gesture(panGesture, including: scale > 1 ? .all : .subviews)
        .task(id: item.id) { await load() }
        .onDisappear {
            // Memory: the cache keeps recent images; the page doesn't need to.
            image = nil
            resetZoom()
        }
        .onChange(of: isCurrent) { if !isCurrent { resetZoom() } }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { scale = min(8, max(1, committedScale * $0.magnification)) }
            .onEnded { _ in
                committedScale = scale
                if scale <= 1.01 { resetZoom() } else { zoomedID = item.id }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: committedOffset.width + value.translation.width,
                                height: committedOffset.height + value.translation.height)
            }
            .onEnded { _ in committedOffset = offset }
    }

    private func toggleZoom() {
        withAnimation(.spring(duration: 0.3)) {
            if scale > 1 {
                resetZoom()
            } else {
                scale = 2.5
                committedScale = 2.5
                zoomedID = item.id
            }
        }
    }

    private func resetZoom() {
        scale = 1
        committedScale = 1
        offset = .zero
        committedOffset = .zero
        if zoomedID == item.id { zoomedID = nil }
    }

    private func load() async {
        if let cached = ImageLoader.shared.cachedImage(for: item, in: location) {
            image = cached
            return
        }
        guard let session = model.session else { return }
        do {
            image = try await ImageLoader.shared.image(for: item, in: location, session: session)
            errorText = nil
        } catch is CancellationError {
            // Page scrolled away.
        } catch {
            errorText = error.localizedDescription
        }
    }
}
