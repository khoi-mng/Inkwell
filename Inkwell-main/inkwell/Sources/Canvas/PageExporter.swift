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
                    drawRules(page.background, in: cg, canvas: canvas)
                }

                if let drawing = drawings[page.id] {
                    let image = drawing.image(from: canvas, scale: 2)
                    image.draw(in: canvas)
                }

                cg.restoreGState()
            }
        }
    }

    private static func drawRules(_ background: PageBackground, in cg: CGContext, canvas: CGRect) {
        switch background {
        case .blank:
            return

        case .lined:
            cg.setStrokeColor(
                UIColor(red: 0.36, green: 0.48, blue: 0.68, alpha: 0.30).cgColor
            )
            cg.setLineWidth(0.8)
            var y = PageMetrics.ruleInset
            while y < canvas.height - PageMetrics.ruleInset {
                cg.move(to: CGPoint(x: PageMetrics.ruleInset, y: y))
                cg.addLine(to: CGPoint(x: canvas.width - PageMetrics.ruleInset, y: y))
                y += PageMetrics.ruleSpacing
            }
            cg.strokePath()

        case .grid:
            cg.setStrokeColor(
                UIColor(red: 0.36, green: 0.48, blue: 0.68, alpha: 0.18).cgColor
            )
            cg.setLineWidth(0.7)

            var x = PageMetrics.gridInset
            while x < canvas.width - PageMetrics.gridInset {
                cg.move(to: CGPoint(x: x, y: PageMetrics.gridInset))
                cg.addLine(to: CGPoint(x: x, y: canvas.height - PageMetrics.gridInset))
                x += PageMetrics.gridSpacing
            }

            var y = PageMetrics.gridInset
            while y < canvas.height - PageMetrics.gridInset {
                cg.move(to: CGPoint(x: PageMetrics.gridInset, y: y))
                cg.addLine(to: CGPoint(x: canvas.width - PageMetrics.gridInset, y: y))
                y += PageMetrics.gridSpacing
            }
            cg.strokePath()
        }
    }
}
