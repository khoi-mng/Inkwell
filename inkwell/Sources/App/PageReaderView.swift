import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Full-page reader: paper/PDF plus ink rendered into one zoomable image.
///
/// Used as the default view on iPhone and available from the toolbar on every
/// device. Drawing happens in the editor canvas, not here.
struct PageReaderView: View {
    let page: PageRef
    let drawingData: Data?
    let pdfPage: PDFPage?

    @State private var image: UIImage? = nil

    init(page: PageRef, drawingData: Data?, pdfPage: PDFPage?) {
        self.page = page
        self.drawingData = drawingData
        self.pdfPage = pdfPage
    }

    var body: some View {
        ZStack {
            Color(uiColor: .secondarySystemBackground)

            if let image {
                ZoomableImageView(image: image, resetToken: 0)
            } else {
                ProgressView()
            }
        }
        .task(id: page.id) {
            render()
        }
        .onChange(of: drawingData) { _, _ in
            // The page can appear before its drawing finishes loading.
            render()
        }
    }

    private func render() {
        let drawing = drawingData.flatMap { try? PKDrawing(data: $0) }
        image = PageImageRenderer.image(
            page: page,
            drawing: drawing,
            pdfPage: pdfPage
        )
    }
}
