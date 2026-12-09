import CoreGraphics
import UIKit

/// Draws the blank/lined/grid paper in canvas coordinates.
///
/// Shared by the PDF exporter and the reader image renderer so both show the
/// same rules at the same positions.
enum PagePaperRenderer {
    static func draw(_ background: PageBackground, in cg: CGContext, canvas: CGRect) {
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
                cg.move(to: CGPoint(x: canvas.minX + PageMetrics.ruleInset, y: y))
                cg.addLine(to: CGPoint(x: canvas.maxX - PageMetrics.ruleInset, y: y))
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
