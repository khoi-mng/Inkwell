import SwiftUI
import UIKit

struct NotebookView: View {
    @State private var model: NotebookEditorModel
    @State private var canvas = InkCanvasController()
    @State private var showPages = false
    @State private var showingDeletePage = false
    @AppStorage("inkwell.allowFingerDrawing") private var allowFingerDrawing = true

    private let onClose: (() -> Void)?

    init(notebook: NotebookManifest, onClose: (() -> Void)? = nil) {
        self.onClose = onClose
        _model = State(initialValue: NotebookEditorModel(notebook: notebook))
    }

    var body: some View {
        VStack(spacing: 0) {
            pageArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message = model.lastError {
                errorBanner(message)
            }

            pageNavigation

            ToolPalette(
                tool: $model.tool,
                canUndo: canvas.canUndo,
                canRedo: canvas.canRedo,
                onUndo: { canvas.undo() },
                onRedo: { canvas.redo() }
            )
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(model.manifest.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .task(id: model.currentPage?.id) {
            if let page = model.currentPage {
                await model.ensureLoaded(page)
            }
        }
        .onDisappear {
            Task { await model.flushDrawings() }
            onClose?()
        }
        .sheet(isPresented: $showPages) {
            PagesSheet(model: model)
        }
        .confirmationDialog(
            "Delete this page?",
            isPresented: $showingDeletePage,
            titleVisibility: .visible
        ) {
            Button("Delete Page", role: .destructive) {
                Task { await model.deleteCurrentPage() }
            }
        }
    }

    // MARK: - Page

    private var pageArea: some View {
        GeometryReader { proxy in
            ZStack {
                if let page = model.currentPage {
                    if model.isLoaded(page) {
                        pageCanvas(page, in: proxy.size)
                    } else {
                        ProgressView()
                    }
                } else {
                    ContentUnavailableView {
                        Label("No pages", systemImage: "doc")
                    } description: {
                        Text("Add a page to start writing.")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func pageCanvas(_ page: PageRef, in size: CGSize) -> some View {
        let scale = fitScale(for: size)

        return ZStack {
            PageBackgroundView(background: page.background)

            InkCanvas(
                drawingData: model.data(for: page),
                tool: model.tool,
                allowFingerDrawing: allowFingerDrawing,
                controller: canvas,
                onDrawingChange: { data in
                    model.updateDrawing(data, for: page.id)
                }
            )
        }
        .frame(width: PageMetrics.size.width, height: PageMetrics.size.height)
        .clipShape(RoundedRectangle(cornerRadius: PageMetrics.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 6)
        .scaleEffect(scale)
        .frame(
            width: PageMetrics.size.width * scale,
            height: PageMetrics.size.height * scale
        )
        .id(page.id)
    }

    private func fitScale(for size: CGSize) -> CGFloat {
        let horizontal = max(size.width - 40, 1) / PageMetrics.size.width
        let vertical = max(size.height - 32, 1) / PageMetrics.size.height
        return min(min(horizontal, vertical), 1)
    }

    // MARK: - Chrome

    private var pageNavigation: some View {
        HStack(spacing: 20) {
            Button {
                model.goToPage(model.currentPageIndex - 1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(model.currentPageIndex <= 0)

            Text("Page \(model.currentPageIndex + 1) of \(max(model.pageCount, 1))")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)

            Button {
                model.goToPage(model.currentPageIndex + 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(model.currentPageIndex >= model.pageCount - 1)
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 6)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .font(.footnote)
                .lineLimit(2)

            Spacer()

            Button("Dismiss") { model.clearError() }
                .font(.footnote)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.red.opacity(0.85))
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                Task { await model.addPage() }
            } label: {
                Label("Add Page", systemImage: "plus.rectangle.on.rectangle")
            }

            Button {
                showPages = true
            } label: {
                Label("Pages", systemImage: "square.stack")
            }

            Menu {
                if let page = model.currentPage {
                    ForEach(PageBackground.allCases, id: \.self) { background in
                        Button {
                            Task { await model.setBackground(background) }
                        } label: {
                            if page.background == background {
                                Label(background.displayName, systemImage: "checkmark")
                            } else {
                                Text(background.displayName)
                            }
                        }
                    }
                    Divider()
                }

                Toggle(isOn: $allowFingerDrawing) {
                    Label("Finger Drawing", systemImage: "hand.draw")
                }

                Divider()

                Button(role: .destructive) {
                    showingDeletePage = true
                } label: {
                    Label("Delete Page", systemImage: "trash")
                }
                .disabled(model.pageCount <= 1)
            } label: {
                Label("Page Options", systemImage: "ellipsis.circle")
            }
        }
    }
}
