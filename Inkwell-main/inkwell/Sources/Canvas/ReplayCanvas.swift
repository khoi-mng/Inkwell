import PencilKit
import SwiftUI
import UIKit

/// Read-only PencilKit layer drawn over the live canvas during audio playback.
///
/// Keeping replay on its own canvas means the real `PKCanvasView` (and its undo
/// stack) is never touched while strokes are being revealed.
struct ReplayCanvas: UIViewRepresentable {
    let drawing: PKDrawing

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isUserInteractionEnabled = false
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        canvas.drawing = drawing
    }
}
