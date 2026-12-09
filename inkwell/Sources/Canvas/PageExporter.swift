import PDFKit
import PencilKit
import UIKit

/// Renders notebook pages into a real A4 PDF: paper, imported PDF page, then ink.
enum PageExporter {
    static func makePDF(
        pages: [PageRef],
        drawings: [UUID: PKDrawing],
        pdfPages: [UUID: PDFPage]
    ) -> Data {
        let canvas = CGRect(origin: .zero, size: PageMetrics.size)
        let paper = CGRect(origin: .zero, size: PageMetrics.paperSize)
        let renderer = UIGraphicsPDFRenderer(bounds: paper)

        return renderer.pdfData { context in
            for page in pages {
                context.beginPage()
                let cg = context.cgContext

                cg.saveGState()
                cg.scaleBy(
                    x: paper.width / canvas.width,
                    y: paper.height / canvas.height
                )

                cg.setFillColor(UIColor.white.cgColor)
                cg.fill(canvas)

                if let pdfPage = pdfPages[page.id] {
                    PDFPageRenderer.draw(pdfPage, in: cg, canvas: canvas)
                } else {
                    PagePaperRenderer.draw(page.background, in: cg, canvas: canvas)
                }

                if let drawing = drawings[page.id] {
                    let image = drawing.image(from: canvas, scale: 2)
                    image.draw(in: canvas)
                }

                cg.restoreGState()
            }
        }
    }
}
