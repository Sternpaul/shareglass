import AVFoundation
import SwiftUI
import UIKit

/// Shared state of an open gallery. Pages read it to know whether they are current,
/// and write to it to show or hide the controls.
@MainActor
@Observable
final class GalleryState {
    let items: [FileItem]
    var currentIndex: Int
    var chromeVisible = true
    private(set) var isZoomed = false
    @ObservationIgnored private var isScrubbing = false

    /// Set by the pager: swiping is off while a page is zoomed or the seek bar is dragged.
    @ObservationIgnored var onPagingLockChanged: ((Bool) -> Void)?

    init(items: [FileItem], currentIndex: Int) {
        self.items = items
        self.currentIndex = currentIndex
    }

    var currentItem: FileItem? { items.indices.contains(currentIndex) ? items[currentIndex] : nil }

    func isCurrent(_ item: FileItem) -> Bool { currentItem?.id == item.id }

    func setZoomed(_ zoomed: Bool) {
        guard zoomed != isZoomed else { return }
        isZoomed = zoomed
        onPagingLockChanged?(isZoomed || isScrubbing)
    }

    func setScrubbing(_ scrubbing: Bool) {
        guard scrubbing != isScrubbing else { return }
        isScrubbing = scrubbing
        onPagingLockChanged?(isZoomed || isScrubbing)
    }

    func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) { chromeVisible.toggle() }
    }

    func hideChrome() {
        guard chromeVisible else { return }
        withAnimation(.easeInOut(duration: 0.25)) { chromeVisible = false }
    }
}

/// Full-screen pager over the photos and videos of a folder. Swipe left/right to move.
/// The pager is UIKit (paging collection view with a zoom scroll view per page), the
/// standard setup for photo viewers; SwiftUI's ScrollView fought the zoom gestures.
struct GalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let location: Location
    @State private var state: GalleryState

    init(items: [FileItem], startAt item: FileItem, location: Location) {
        self.location = location
        let index = items.firstIndex { $0.id == item.id } ?? 0
        _state = State(initialValue: GalleryState(items: items, currentIndex: index))
    }

    var body: some View {
        GalleryPager(state: state, location: location, model: model)
            .ignoresSafeArea()
            .background(Color.black.ignoresSafeArea())
            .overlay(alignment: .top) {
                if state.chromeVisible { topBar.transition(.opacity) }
            }
            // Constant, so the layout never changes while zooming.
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
            .onAppear(perform: activateAudio)
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: state.currentIndex) { prefetchNeighbors() }
            .task { prefetchNeighbors() }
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
                Text(state.currentItem?.name ?? "")
                    .font(.headline)
                    .lineLimit(1)
                if state.items.count > 1 {
                    Text("\(state.currentIndex + 1) of \(state.items.count)")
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
        guard let session = model.session else { return }
        let index = state.currentIndex
        for neighbor in [index + 1, index - 1, index + 2] where state.items.indices.contains(neighbor) {
            let item = state.items[neighbor]
            guard item.kind.isImage else { continue }
            Task(priority: .utility) {
                _ = try? await ImageLoader.shared.image(for: item, in: location, session: session)
            }
        }
    }
}

/// One page: a photo or a video/audio file.
private struct GalleryPage: View {
    let item: FileItem
    let location: Location
    let state: GalleryState

    var body: some View {
        if item.kind.isVideo || item.kind == .audio {
            VideoPage(item: item, location: location, state: state)
        } else {
            ImagePage(item: item, location: location, state: state)
        }
    }
}

// MARK: - UIKit pager

private struct GalleryPager: UIViewRepresentable {
    let state: GalleryState
    let location: Location
    let model: AppModel

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state, location: location, model: model)
    }

    func makeUIView(context: Context) -> PagerCollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero

        let view = PagerCollectionView(frame: .zero, collectionViewLayout: layout)
        view.pageIndex = state.currentIndex
        view.isPagingEnabled = true
        view.backgroundColor = .black
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.alwaysBounceVertical = false
        // Paging only with one finger, so a pinch never moves the page.
        view.panGestureRecognizer.maximumNumberOfTouches = 1
        view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: Coordinator.cellID)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator

        state.onPagingLockChanged = { [weak view] locked in
            view?.isScrollEnabled = !locked
        }
        return view
    }

    func updateUIView(_ view: PagerCollectionView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        static let cellID = "page"
        let state: GalleryState
        let location: Location
        let model: AppModel

        init(state: GalleryState, location: Location, model: AppModel) {
            self.state = state
            self.location = location
            self.model = model
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            state.items.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.cellID, for: indexPath)
            let item = state.items[indexPath.item]
            cell.contentConfiguration = UIHostingConfiguration {
                GalleryPage(item: item, location: location, state: state)
                    .environment(model)
                    // Fresh view state per file when a cell is reused.
                    .id(item.id)
            }
            .margins(.all, 0)
            cell.backgroundColor = .black
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            collectionView.bounds.size
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let pager = scrollView as? PagerCollectionView, scrollView.bounds.width > 0,
                  !pager.isAdjustingLayout
            else { return }
            let index = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
            let clamped = min(max(index, 0), state.items.count - 1)
            if clamped != state.currentIndex {
                state.currentIndex = clamped
                pager.pageIndex = clamped
            }
        }
    }
}

/// Keeps the current page when its size changes (first layout, rotation).
private final class PagerCollectionView: UICollectionView {
    var pageIndex = 0
    private(set) var isAdjustingLayout = false
    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        if bounds.size != lastSize, bounds.width > 0 {
            lastSize = bounds.size
            isAdjustingLayout = true
            collectionViewLayout.invalidateLayout()
            super.layoutSubviews()
            contentOffset = CGPoint(x: CGFloat(pageIndex) * bounds.width, y: 0)
            isAdjustingLayout = false
        } else {
            super.layoutSubviews()
        }
    }
}

// MARK: - Photo page

/// One photo: loads at screen size; pinch or double-tap to zoom, pan while zoomed.
struct ImagePage: View {
    @Environment(AppModel.self) private var model
    let item: FileItem
    let location: Location
    let state: GalleryState

    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var imageView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        return view
    }()
    @State private var zoom = ZoomController()

    private var isCurrent: Bool { state.isCurrent(item) }

    var body: some View {
        ZStack {
            ZoomableView(
                content: imageView,
                aspect: image?.size,
                controller: zoom,
                onSingleTap: { state.toggleChrome() },
                onZoomBegan: { state.hideChrome() },
                onZoomChanged: { zoomed in state.setZoomed(zoomed) }
            )
            if image == nil {
                Group {
                    if let errorText {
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
                .allowsHitTesting(false)
            }
        }
        .task(id: item.id) { await load() }
        .onDisappear {
            // Memory: the cache keeps recent images; the page doesn't need to.
            setImage(nil)
            zoom.reset()
        }
        .onChange(of: isCurrent) {
            if !isCurrent { zoom.reset() }
        }
    }

    private func setImage(_ newImage: UIImage?) {
        image = newImage
        imageView.image = newImage
    }

    private func load() async {
        if let cached = ImageLoader.shared.cachedImage(for: item, in: location) {
            setImage(cached)
            return
        }
        guard let session = model.session else { return }
        do {
            setImage(try await ImageLoader.shared.image(for: item, in: location, session: session))
            errorText = nil
        } catch is CancellationError {
            // Page scrolled away.
        } catch {
            errorText = error.localizedDescription
        }
    }
}
