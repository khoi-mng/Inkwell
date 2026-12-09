import SwiftUI
import UIKit

/// Reader surface: pinch to zoom, drag to pan, double-tap to toggle zoom.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    let resetToken: Int

    func makeUIView(context: Context) -> ZoomScrollView {
        let view = ZoomScrollView()
        view.imageView.image = image
        return view
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        if view.imageView.image !== image {
            view.imageView.image = image
            view.resetForNewImage()
        }

        if context.coordinator.resetToken != resetToken {
            context.coordinator.resetToken = resetToken
            view.resetZoom()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var resetToken = 0
    }
}

/// `UIScrollView` with a single zoomable image.
final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()

    private var configured = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        delegate = self
        bouncesZoom = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(
            target: self,
            action: #selector(handleDoubleTap)
        )
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
    }

    func resetForNewImage() {
        configured = false
        zoomScale = 1
        setNeedsLayout()
    }

    func resetZoom() {
        guard configured else { return }
        setZoomScale(minimumZoomScale, animated: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        guard bounds.width > 0, bounds.height > 0,
              let size = imageView.image?.size,
              size.width > 0, size.height > 0
        else { return }

        let fit = min(bounds.width / size.width, bounds.height / size.height)
        let wasAtFit = !configured || abs(zoomScale - minimumZoomScale) < 0.01

        if !configured {
            configured = true
            imageView.frame = CGRect(origin: .zero, size: size)
            contentSize = size
        }

        minimumZoomScale = fit
        maximumZoomScale = max(max(fit * 1.5, 1.25), fit + 0.01)

        // Refit when the window resizes, but leave a user's zoom alone.
        if wasAtFit || zoomScale < fit, abs(zoomScale - fit) > 0.001 {
            zoomScale = fit
        }

        centerContent()
    }

    private func centerContent() {
        let scaled = CGSize(
            width: imageView.bounds.width * zoomScale,
            height: imageView.bounds.height * zoomScale
        )
        let horizontal = max((bounds.width - scaled.width) / 2, 0)
        let vertical = max((bounds.height - scaled.height) / 2, 0)
        let insets = UIEdgeInsets(
            top: vertical,
            left: horizontal,
            bottom: vertical,
            right: horizontal
        )
        if contentInset != insets {
            contentInset = insets
        }
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.01 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }

        let target = min(maximumZoomScale, max(minimumZoomScale * 2.2, 1))
        guard target > minimumZoomScale else { return }

        let point = recognizer.location(in: imageView)
        let width = bounds.width / target
        let height = bounds.height / target
        zoom(
            to: CGRect(
                x: point.x - width / 2,
                y: point.y - height / 2,
                width: width,
                height: height
            ),
            animated: true
        )
    }
}
