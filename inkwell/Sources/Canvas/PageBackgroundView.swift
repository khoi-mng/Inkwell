import SwiftUI

/// Paper background drawn at page coordinates, underneath the ink canvas.
struct PageBackgroundView: View {
    let background: PageBackground

    private let lineColor = Color(red: 0.36, green: 0.48, blue: 0.68).opacity(0.30)
    private let gridColor = Color(red: 0.36, green: 0.48, blue: 0.68).opacity(0.18)

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))

            switch background {
            case .blank:
                break

            case .lined:
                var path = Path()
                var y = PageMetrics.ruleInset
                while y < size.height - PageMetrics.ruleInset {
                    path.move(to: CGPoint(x: PageMetrics.ruleInset, y: y))
                    path.addLine(to: CGPoint(x: size.width - PageMetrics.ruleInset, y: y))
                    y += PageMetrics.ruleSpacing
                }
                context.stroke(path, with: .color(lineColor), lineWidth: 0.8)

            case .grid:
                var path = Path()
                var x = PageMetrics.gridInset
                while x < size.width - PageMetrics.gridInset {
                    path.move(to: CGPoint(x: x, y: PageMetrics.gridInset))
                    path.addLine(to: CGPoint(x: x, y: size.height - PageMetrics.gridInset))
                    x += PageMetrics.gridSpacing
                }
                var y = PageMetrics.gridInset
                while y < size.height - PageMetrics.gridInset {
                    path.move(to: CGPoint(x: PageMetrics.gridInset, y: y))
                    path.addLine(to: CGPoint(x: size.width - PageMetrics.gridInset, y: y))
                    y += PageMetrics.gridSpacing
                }
                context.stroke(path, with: .color(gridColor), lineWidth: 0.7)
            }
        }
        .allowsHitTesting(false)
    }
}
