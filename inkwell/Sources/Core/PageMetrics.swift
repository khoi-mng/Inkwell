import CoreGraphics

/// One canonical page size in page points, shared by every device.
///
/// PencilKit stores strokes in the canvas coordinate space, so the canvas must
/// have the same logical size on iPad, iPhone and Mac. The editor scales the
/// page down to fit the window instead of resizing the canvas.
enum PageMetrics {
    static let size = CGSize(width: 1024, height: 1448) // A4 ratio
    static let cornerRadius: CGFloat = 6

    static let ruleInset: CGFloat = 48
    static let ruleSpacing: CGFloat = 34

    static let gridInset: CGFloat = 40
    static let gridSpacing: CGFloat = 26
}
