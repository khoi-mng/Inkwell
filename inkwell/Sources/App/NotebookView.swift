import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NotebookView: View {
    @State private var model: NotebookEditorModel
    @State private var canvas = InkCanvasController()
    @State private var showPages = false
    @State private var showingDeletePage = false
    @State private var showImporter = false
    @State private var exportItem: ExportItem?
    @AppStorage("inkwell.allowFingerDrawing") private var allowFingerDrawing = true
    @Environment(\.scenePhase) private var scenePhase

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

            AudioBar(model: model)

            ToolPalette(
                tool: $model.tool,
                canUndo: canvas.canUndo && !model.isPlaybackActive,
                canRedo: canvas.canRedo && !model.isPlaybackActive,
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
            model.stopPlayback()
            Task {
                await model.stopRecording()
                await model.flushDrawings()
            }
            onClose?()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                Task { await model.stopRecording() }
                model.pausePlayback()
            }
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
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.importPDF(from: url) }
            case .failure(let error):
                model.reportError(error.localizedDescription)
            }
        }
        .sheet(item: $exportItem) { item in
            ShareSheet(items: [item.url])
        }
        .overlay {
            if model.isImporting {
                ProgressView("Importing PDF…")
                    .padding(20)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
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
            if page.hasPDF {
                Color.white
                PDFPageBackgroundView(page: model.pdfPage(for: page))
            } else {
                PageBackgroundView(background: page.background)
            }

            InkCanvas(
                drawingData: model.data(for: page),
                tool: model.tool,
                allowFingerDrawing: allowFingerDrawing,
                controller: canvas,
                onDrawingChange: { data in
                    model.updateDrawing(data, for: page.id)
                }
            )
            .opacity(model.isPlaybackActive ? 0 : 1)
            .allowsHitTesting(!model.isPlaybackActive)

            if let replay = model.replayDrawing {
                ReplayCanvas(drawing: replay)
                    .allowsHitTesting(false)
            }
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

            Button {
                showImporter = true
            } label: {
                Label("Import PDF", systemImage: "doc.badge.plus")
            }

            Menu {
                Button {
                    exportAndShare(currentPageOnly: false)
                } label: {
                    Label("Share Notebook PDF", systemImage: "square.and.arrow.up")
                }

                Button {
                    exportAndShare(currentPageOnly: true)
                } label: {
                    Label("Share This Page", systemImage: "square.and.arrow.up.on.square")
                }

                Divider()

                Button {
                    exportAndPrint(currentPageOnly: false)
                } label: {
                    Label("Print Notebook", systemImage: "printer")
                }

                Button {
                    exportAndPrint(currentPageOnly: true)
                } label: {
                    Label("Print This Page", systemImage: "printer.dotmatrix")
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }

            Menu {
                if let page = model.currentPage {
                    if page.hasPDF {
                        Label("PDF Page", systemImage: "doc.richtext")
                    } else {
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

    // MARK: - Export

    private func exportAndShare(currentPageOnly: Bool) {
        Task { @MainActor in
            guard let url = await model.exportPDF(currentPageOnly: currentPageOnly) else { return }
            exportItem = ExportItem(url: url)
        }
    }

    private func exportAndPrint(currentPageOnly: Bool) {
        Task { @MainActor in
            guard let url = await model.exportPDF(currentPageOnly: currentPageOnly) else { return }
            printPDF(url)
        }
    }

    private func printPDF(_ url: URL) {
        let info = UIPrintInfo.printInfo()
        info.jobName = model.manifest.title
        info.outputType = .general

        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = url

        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
            controller.present(
                from: CGRect(
                    x: window.bounds.midX,
                    y: window.bounds.midY,
                    width: 1,
                    height: 1
                ),
                in: window,
                animated: true,
                completionHandler: nil
            )
        } else {
            controller.present(animated: true, completionHandler: nil)
        }
    }
}

private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}
