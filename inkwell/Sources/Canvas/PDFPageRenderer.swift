import CoreGraphics
import PDFKit

/// Draws a single PDF page, aspect-fit and centered, in canvas coordinates.
///
/// Both the live editor background and the PDF exporter call this, so what you
/// see on screen is what ends up in the exported file.
enum PDFPageRenderer {
    /// - Parameters:
    ///   - page: PDFKit page to draw.
    ///   - context: A y-down UIKit context.
    ///   - canvas: Destination rect in canvas points, usually `0,0,1024,1448`.
    static func draw(_ page: PDFPage, in context: CGContext, canvas: CGRect) {
        guard let cgPage = page.pageRef else { return }

        let box = cgPage.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return }

        let available = canvas.insetBy(dx: PageMetrics.pdfInset, dy: PageMetrics.pdfInset)
        guard available.width > 0, available.height > 0 else { return }

        // Core Graphics applies the page's own /Rotate value inside
        // `getDrawingTransform`, so a quarter-turned page is displayed with
        // its width and height swapped. Size the target to match.
        let rotation = page.rotation
        let isQuarterTurn = rotation % 180 != 0
        let displayWidth = isQuarterTurn ? box.height : box.width
        let displayHeight = isQuarterTurn ? box.width : box.height

        let scale = min(available.width / displayWidth, available.height / displayHeight)
        let size = CGSize(width: displayWidth * scale, height: displayHeight * scale)
        let origin = CGPoint(
            x: canvas.minX + (canvas.width - size.width) / 2,
            y: canvas.minY + (canvas.height - size.height) / 2
        )

        context.saveGState()
        // Flip to PDF coordinates (origin bottom-left, y up).
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)

        // The page is centered, so the same rect works in the flipped space.
        let target = CGRect(origin: origin, size: size)
        context.concatenate(
            cgPage.getDrawingTransform(
                .cropBox,
                rect: target,
                rotate: 0,
                preserveAspectRatio: true
            )
        )
        context.drawPDFPage(cgPage)
        context.restoreGState()
    }
}
