import Observation
import PencilKit
import SwiftUI
import UIKit

/// Owns a reference to the live canvas so the SwiftUI palette can undo/redo.
@Observable
final class InkCanvasController {
    var canvasView: PKCanvasView?
    private(set) var canUndo = false
    private(set) var canRedo = false

    func undo() {
        canvasView?.undoManager?.undo()
        refresh()
    }

    func redo() {
        canvasView?.undoManager?.redo()
        refresh()
    }

    func attach(_ view: PKCanvasView) {
        canvasView = view
        refresh()
    }

    func refresh() {
        let undoable = canvasView?.undoManager?.canUndo ?? false
        let redoable = canvasView?.undoManager?.canRedo ?? false
        if undoable != canUndo { canUndo = undoable }
        if redoable != canRedo { canRedo = redoable }
    }
}

/// PencilKit canvas at canonical page size.
///
/// The page is never resized to the window: the parent scales this view, so a
/// stroke has identical coordinates on every device.
struct InkCanvas: UIViewRepresentable {
    let drawingData: Data?
    let tool: InkTool
    let allowFingerDrawing: Bool
    let controller: InkCanvasController
    let onDrawingChange: (Data) -> Void

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.alwaysBounceVertical = false
        canvas.alwaysBounceHorizontal = false
        canvas.isScrollEnabled = false
        canvas.drawingPolicy = allowFingerDrawing ? .anyInput : .pencilOnly
        canvas.tool = Self.makeTool(tool)

        if let drawingData, let drawing = try? PKDrawing(data: drawingData) {
            canvas.drawing = drawing
        }

        context.coordinator.lastTool = tool
        context.coordinator.lastAllowFingerDrawing = allowFingerDrawing
        controller.attach(canvas)
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.onDrawingChange = onDrawingChange

        if context.coordinator.lastTool != tool {
            canvas.tool = Self.makeTool(tool)
            context.coordinator.lastTool = tool
        }

        if context.coordinator.lastAllowFingerDrawing != allowFingerDrawing {
            canvas.drawingPolicy = allowFingerDrawing ? .anyInput : .pencilOnly
            context.coordinator.lastAllowFingerDrawing = allowFingerDrawing
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, onDrawingChange: onDrawingChange)
    }

    private static func makeTool(_ tool: InkTool) -> PKTool {
        switch tool.kind {
        case .pen:
            return PKInkingTool(.pen, color: UIColor(tool.color), width: CGFloat(tool.width))
        case .highlighter:
            return PKInkingTool(
                .marker,
                color: UIColor(tool.color).withAlphaComponent(0.9),
                width: CGFloat(tool.width * 3.5)
            )
        case .eraser:
            return PKEraserTool(.bitmap, width: CGFloat(tool.eraserWidth))
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var onDrawingChange: (Data) -> Void
        var lastTool: InkTool?
        var lastAllowFingerDrawing: Bool?

        private let controller: InkCanvasController

        init(controller: InkCanvasController, onDrawingChange: @escaping (Data) -> Void) {
            self.controller = controller
            self.onDrawingChange = onDrawingChange
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            controller.refresh()
            onDrawingChange(canvasView.drawing.dataRepresentation())
        }
    }
}
