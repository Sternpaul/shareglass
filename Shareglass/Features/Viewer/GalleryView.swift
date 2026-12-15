import AVFoundation
import SwiftUI
import UIKit

/// Shared state of an open gallery. Pages read it to know whether they are current,
/// and write to it to show or hide the controls.
@MainActor
@Observable
final class GalleryState {
    private(set) var items: [FileItem]
    private(set) var currentIndex: Int
    var chromeVisible = true
    /// Set in shuffle mode: how many files the shuffle draws from (grows while scanning).
    var shuffleCount: Int?
    private(set) var isZoomed = false
    @ObservationIgnored private var isScrubbing = false

    /// Set by the pager: swiping is off while a page is zoomed or the seek bar is dragged.
    @ObservationIgnored var onPagingLockChanged: ((Bool) -> Void)?
    /// Called after the user moved to another page (shuffle mode adds more files ahead).
    @ObservationIgnored var onIndexChanged: ((Int) -> Void)?

    init(items: [FileItem], currentIndex: Int) {
        self.items = items
        self.currentIndex = currentIndex
    }

    var currentItem: FileItem? { items.indices.contains(currentIndex) ? items[currentIndex] : nil }

    /// Pages compare by position, because a shuffle can show the same file more than once.
    func isCurrent(_ index: Int) -> Bool { currentIndex == index }

    func select(_ index: Int) {
        guard index != currentIndex, items.indices.contains(index) else { return }
        currentIndex = index
        onIndexChanged?(index)
    }

    func append(_ newItems: [FileItem]) {
        items.append(contentsOf: newItems)
    }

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
/// The pager is UIKit (page view controller with a zoom scroll view per page), the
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

    init(state: GalleryState, location: Location) {
        self.location = location
        _state = State(initialValue: state)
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
                if let shuffleCount = state.shuffleCount {
                    Label("Shuffle · \(shuffleCount) files", systemImage: "shuffle")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                } else if state.items.count > 1 {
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
    let index: Int
    let location: Location
    let state: GalleryState

    var body: some View {
        if item.kind.isVideo || item.kind == .audio {
            VideoPage(item: item, index: index, location: location, state: state)
        } else {
            ImagePage(item: item, index: index, location: location, state: state)
        }
    }
}

// MARK: - UIKit pager

/// UIPageViewController with one SwiftUI hosting controller per page. (SwiftUI pages inside
/// collection view cells stopped redrawing their controls, so pages are real view controllers.)
private struct GalleryPager: UIViewControllerRepresentable {
    let state: GalleryState
    let location: Location
    let model: AppModel

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state, location: location, model: model)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                         options: [.interPageSpacing: 16])
        pager.view.backgroundColor = .black
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.setViewControllers([context.coordinator.page(at: state.currentIndex)],
                                 direction: .forward, animated: false)

        if let scrollView = pager.view.subviews.compactMap({ $0 as? UIScrollView }).first {
            // Paging only with one finger, so a pinch never moves the page.
            scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
            scrollView.delaysContentTouches = false
            state.onPagingLockChanged = { [weak scrollView] locked in
                scrollView?.isScrollEnabled = !locked
            }
        }
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        let state: GalleryState
        let location: Location
        let model: AppModel

        init(state: GalleryState, location: Location, model: AppModel) {
            self.state = state
            self.location = location
            self.model = model
        }

        func page(at index: Int) -> PageController {
            let item = state.items[index]
            let root = GalleryPage(item: item, index: index, location: location, state: state)
                .environment(model)
                .ignoresSafeArea()
            return PageController(index: index, rootView: AnyView(root))
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let page = viewController as? PageController, page.index > 0 else { return nil }
            return self.page(at: page.index - 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let page = viewController as? PageController, page.index + 1 < state.items.count else { return nil }
            return self.page(at: page.index + 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard let current = pageViewController.viewControllers?.first as? PageController else { return }
            state.select(current.index)
        }
    }
}

private final class PageController: UIHostingController<AnyView> {
    let index: Int

    init(index: Int, rootView: AnyView) {
        self.index = index
        super.init(rootView: rootView)
        view.backgroundColor = .black
        safeAreaRegions = []
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder: NSCoder) { fatalError("not used") }
}

// MARK: - Photo page

/// One photo: loads at screen size; pinch or double-tap to zoom, pan while zoomed.
struct ImagePage: View {
    @Environment(AppModel.self) private var model
    let item: FileItem
    let index: Int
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

    private var isCurrent: Bool { state.isCurrent(index) }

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
