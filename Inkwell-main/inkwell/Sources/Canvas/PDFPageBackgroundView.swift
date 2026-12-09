import PDFKit
import SwiftUI
import UIKit

/// Vector PDF page drawn underneath the ink canvas.
struct PDFPageBackgroundView: UIViewRepresentable {
    let page: PDFPage?

    func makeUIView(context: Context) -> PDFPageView {
        let view = PDFPageView(frame: .zero)
        view.page = page
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        return view
    }

    func updateUIView(_ view: PDFPageView, context: Context) {
        // PDFKit may hand back a new PDFPage wrapper on each lookup; the
        // underlying CGPDFPage is the stable identity. Only redraw when the
        // displayed page actually changes.
        guard view.page?.pageRef !== page?.pageRef
            || view.page?.rotation != page?.rotation
        else { return }
        view.page = page
        view.setNeedsDisplay()
    }

    final class PDFPageView: UIView {
        var page: PDFPage?

        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext(), let page else { return }
            PDFPageRenderer.draw(
                page,
                in: context,
                canvas: CGRect(origin: .zero, size: bounds.size)
            )
        }
    }
}
