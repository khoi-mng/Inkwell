import CoreGraphics

/// One canonical page size in page points, shared by every device.
///
/// PencilKit stores strokes in the canvas coordinate space, so the canvas must
/// have the same logical size on iPad, iPhone and Mac. The editor scales the
/// page down to fit the window instead of resizing the canvas.
enum PageMetrics {
    static let size = CGSize(width: 1024, height: 1448) // A4 ratio
    static let cornerRadius: CGFloat = 6

    /// A4 in PDF points (72 dpi). Exported pages use real paper size so print
    /// dialogs don't have to scale a 14-inch page down.
    static let paperSize = CGSize(width: 595.28, height: 841.89)

    /// Margin around an imported PDF page, in canvas points.
    static let pdfInset: CGFloat = 24

    static let ruleInset: CGFloat = 48
    static let ruleSpacing: CGFloat = 34

    static let gridInset: CGFloat = 40
    static let gridSpacing: CGFloat = 26
}
