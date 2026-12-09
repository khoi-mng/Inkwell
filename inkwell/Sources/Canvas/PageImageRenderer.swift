import PDFKit
import PencilKit
import UIKit

/// Renders one page into a single bitmap for reader mode.
///
/// Reader mode needs one image it can zoom and pan, instead of a PDF view and a
/// PencilKit canvas that would have to zoom in lockstep.
enum PageImageRenderer {
    /// - Parameter scale: pixels per page point. 2.5 keeps zoomed text sharp
    ///   without allocating a 50 MB image.
    static func image(
        page: PageRef,
        drawing: PKDrawing?,
        pdfPage: PDFPage?,
        scale: CGFloat = 2.5
    ) -> UIImage {
        let canvas = CGRect(origin: .zero, size: PageMetrics.size)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = max(scale, 1)
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvas.size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(canvas)

            if let pdfPage {
                PDFPageRenderer.draw(pdfPage, in: cg, canvas: canvas)
            } else {
                PagePaperRenderer.draw(page.background, in: cg, canvas: canvas)
            }

            if let drawing {
                let ink = drawing.image(from: canvas, scale: format.scale)
                ink.draw(in: canvas)
            }
        }
    }
}
