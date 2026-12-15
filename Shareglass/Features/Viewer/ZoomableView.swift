import SwiftUI
import UIKit

/// Lets SwiftUI pages drive their zoom view (reset when swiped away, fill for videos).
@MainActor
final class ZoomController {
    fileprivate weak var view: ZoomScrollView?

    var isZoomed: Bool { (view?.zoomScale ?? 1) > 1.01 }

    func reset(animated: Bool = false) {
        view?.setZoomScale(1, animated: animated)
    }

    /// Zooms so the content covers the whole screen, or back to fit.
    func toggleFill() {
        view?.toggleFill()
    }
}

/// Native iOS zooming: pinch at the fingers, pan while zoomed, bounce at the limits.
/// Also owns the taps, because UIKit content (like VLC's video view) swallows SwiftUI taps.
struct ZoomableView: UIViewRepresentable {
    /// The view to zoom. Must stay the same instance for the page's lifetime.
    let content: UIView
    /// Aspect ratio of the content; nil = fill the available space.
    var aspect: CGSize?
    var controller: ZoomController?
    var onSingleTap: () -> Void = {}
    /// Return true to handle the double tap yourself (point and width are in screen space).
    var onDoubleTap: ((CGPoint, CGFloat) -> Bool)?
    var onZoomChanged: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> ZoomScrollView {
        let view = ZoomScrollView(content: content)
        controller?.view = view
        return view
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        controller?.view = view
        view.onSingleTap = onSingleTap
        view.onDoubleTap = onDoubleTap
        view.onZoomChanged = onZoomChanged
        view.aspect = aspect
    }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let content: UIView
    var onSingleTap: (() -> Void)?
    var onDoubleTap: ((CGPoint, CGFloat) -> Bool)?
    var onZoomChanged: ((Bool) -> Void)?

    var aspect: CGSize? {
        didSet {
            if oldValue != aspect {
                needsFit = true
                setNeedsLayout()
            }
        }
    }

    private var needsFit = true
    private var lastBoundsSize: CGSize = .zero
    private var reportedZoomed = false

    init(content: UIView) {
        self.content = content
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 8
        bouncesZoom = true
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear
        // Not zoomed: let the gallery pager handle horizontal swipes.
        panGestureRecognizer.isEnabled = false

        content.removeFromSuperview()
        addSubview(content)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(doubleTap)
        addGestureRecognizer(singleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBoundsSize || needsFit {
            lastBoundsSize = bounds.size
            needsFit = false
            if zoomScale != 1 { setZoomScale(1, animated: false) }
            let size = fittedSize()
            content.frame = CGRect(origin: .zero, size: size)
            contentSize = size
        }
        centerContent()
    }

    func toggleFill() {
        if zoomScale > 1.01 {
            setZoomScale(1, animated: true)
            return
        }
        let base = content.bounds.size
        guard base.width > 0, base.height > 0 else { return }
        let scale = min(max(bounds.width / base.width, bounds.height / base.height), maximumZoomScale)
        guard scale > 1.01 else { return }
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        let rect = CGRect(x: (base.width - size.width) / 2, y: (base.height - size.height) / 2,
                          width: size.width, height: size.height)
        zoom(to: rect, animated: true)
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        let zoomed = zoomScale > 1.01
        panGestureRecognizer.isEnabled = zoomed
        if zoomed != reportedZoomed {
            reportedZoomed = zoomed
            onZoomChanged?(zoomed)
        }
    }

    // MARK: Private

    private func fittedSize() -> CGSize {
        guard let aspect, aspect.width > 0, aspect.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds.size
        }
        let scale = min(bounds.width / aspect.width, bounds.height / aspect.height)
        return CGSize(width: aspect.width * scale, height: aspect.height * scale)
    }

    /// Keeps content centered when it is smaller than the screen.
    private func centerContent() {
        let width = max(bounds.width, contentSize.width)
        let height = max(bounds.height, contentSize.height)
        content.center = CGPoint(x: width / 2, y: height / 2)
    }

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        let onScreen = CGPoint(x: point.x - bounds.origin.x, y: point.y - bounds.origin.y)
        if onDoubleTap?(onScreen, bounds.width) == true { return }

        if zoomScale > 1.01 {
            setZoomScale(1, animated: true)
        } else {
            let target = recognizer.location(in: content)
            let scale: CGFloat = 2.5
            let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
            zoom(to: CGRect(x: target.x - size.width / 2, y: target.y - size.height / 2,
                            width: size.width, height: size.height), animated: true)
        }
    }
}
