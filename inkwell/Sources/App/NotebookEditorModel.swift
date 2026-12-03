import Foundation
import Observation
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Editing state for a single notebook: current page, tool, cached drawings.
@Observable
final class NotebookEditorModel {
    private(set) var manifest: NotebookManifest
    private(set) var lastError: String?

    var currentPageIndex: Int = 0
    var tool = InkTool()
    private(set) var isImporting = false

    private let store: NotebookStore
    private var drawingCache: [UUID: Data] = [:]
    private var loadedPages: Set<UUID> = []
    private var saveTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var pdfDocuments: [String: PDFDocument] = [:]

    init(notebook: NotebookManifest, store: NotebookStore = .shared) {
        self.manifest = notebook
        self.store = store
    }

    var pageCount: Int { manifest.pages.count }

    var currentPage: PageRef? {
        guard manifest.pages.indices.contains(currentPageIndex) else {
            return manifest.pages.first
        }
        return manifest.pages[currentPageIndex]
    }

    func data(for page: PageRef) -> Data? {
        drawingCache[page.id]
    }

    func isLoaded(_ page: PageRef) -> Bool {
        loadedPages.contains(page.id)
    }

    func clearError() {
        lastError = nil
    }

    func reportError(_ message: String) {
        lastError = message
    }

    @MainActor
    func ensureLoaded(_ page: PageRef) async {
        guard !loadedPages.contains(page.id) else { return }
        loadPDFDocumentIfNeeded(for: page)

        do {
            let data = try await store.loadDrawing(
                notebookID: manifest.id,
                pageID: page.id
            )
            drawingCache[page.id] = data
            loadedPages.insert(page.id)
        } catch {
            lastError = error.localizedDescription
            // Don't spin forever on a read failure; show an empty page instead.
            loadedPages.insert(page.id)
        }
    }

    func pdfPage(for page: PageRef) -> PDFPage? {
        guard let path = page.pdfPath, let index = page.pdfPageIndex else { return nil }
        loadPDFDocumentIfNeeded(for: page)
        return pdfDocuments[path]?.page(at: index)
    }

    /// PDFKit documents are cached per asset so all pages of an imported file
    /// share one document. This also lets export render pages the user never
    /// opened in this session.
    private func loadPDFDocumentIfNeeded(for page: PageRef) {
        guard let path = page.pdfPath, pdfDocuments[path] == nil else { return }
        let url = store.assetURL(notebookID: manifest.id, relativePath: path)
        pdfDocuments[path] = PDFDocument(url: url)
    }

    func goToPage(_ index: Int) {
        guard manifest.pages.indices.contains(index) else { return }
        currentPageIndex = index
        // Persist the page we just left instead of waiting for its debounce.
        Task { await flushDrawings() }
    }

    // MARK: - Ink

    func updateDrawing(_ data: Data, for pageID: UUID) {
        drawingCache[pageID] = data
        loadedPages.insert(pageID)

        saveTasks[pageID]?.cancel()
        saveTasks[pageID] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.persistDrawing(pageID)
        }
    }

    /// Writes every pending drawing immediately. Call when leaving the editor.
    @MainActor
    func flushDrawings() async {
        let pending = Array(saveTasks.keys)
        for id in pending {
            saveTasks[id]?.cancel()
        }
        saveTasks.removeAll()

        for id in pending {
            await persistDrawing(id)
        }
    }

    @MainActor
    private func persistDrawing(_ pageID: UUID) async {
        guard let data = drawingCache[pageID] else { return }
        do {
            try await store.saveDrawing(
                notebookID: manifest.id,
                pageID: pageID,
                data: data
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - PDF

    @MainActor
    func importPDF(from url: URL) async {
        isImporting = true
        lastError = nil
        defer { isImporting = false }

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        do {
            let data = try Data(contentsOf: url)
            guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                lastError = "That file isn't a readable PDF."
                return
            }

            let assetID = UUID()
            let path = try await store.addPDFAsset(
                data,
                notebookID: manifest.id,
                assetID: assetID
            )
            pdfDocuments[path] = document

            let pages = (0..<document.pageCount).map { index in
                PageRef(background: .blank, pdfPath: path, pdfPageIndex: index)
            }

            manifest = try await store.insertPages(
                pages,
                notebookID: manifest.id,
                after: currentPage?.id
            )
            for page in pages {
                loadedPages.insert(page.id)
            }

            if let first = pages.first,
               let index = manifest.pages.firstIndex(where: { $0.id == first.id }) {
                currentPageIndex = index
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func exportPDF(currentPageOnly: Bool = false) async -> URL? {
        lastError = nil
        await flushDrawings()

        let pages: [PageRef]
        if currentPageOnly {
            guard let page = currentPage else { return nil }
            pages = [page]
        } else {
            pages = manifest.pages
        }

        var drawings: [UUID: PKDrawing] = [:]
        for page in pages {
            var data = drawingCache[page.id]
            if data == nil {
                data = try? await store.loadDrawing(
                    notebookID: manifest.id,
                    pageID: page.id
                )
            }
            if let data, let drawing = try? PKDrawing(data: data) {
                drawings[page.id] = drawing
            }
        }

        var pdfPages: [UUID: PDFPage] = [:]
        for page in pages {
            if let pdfPage = pdfPage(for: page) {
                pdfPages[page.id] = pdfPage
            }
        }

        let data = PageExporter.makePDF(
            pages: pages,
            drawings: drawings,
            pdfPages: pdfPages
        )

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(exportFileName(currentPageOnly: currentPageOnly))

        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    private func exportFileName(currentPageOnly: Bool) -> String {
        let trimmed = manifest.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let base = safe.isEmpty ? "Notebook" : safe
        let suffix = currentPageOnly ? " - Page \(currentPageIndex + 1)" : ""
        return base + suffix + ".pdf"
    }

    // MARK: - Pages

    @MainActor
    func addPage() async {
        let page = PageRef(background: currentPage?.background ?? .blank)
        do {
            manifest = try await store.insertPage(
                page,
                notebookID: manifest.id,
                after: currentPage?.id
            )
            loadedPages.insert(page.id)
            if let index = manifest.pages.firstIndex(where: { $0.id == page.id }) {
                currentPageIndex = index
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func deleteCurrentPage() async {
        guard let page = currentPage else { return }
        guard manifest.pages.count > 1 else {
            lastError = "A notebook needs at least one page."
            return
        }

        do {
            manifest = try await store.removePage(page.id, notebookID: manifest.id)
            forget(page.id)
            currentPageIndex = min(currentPageIndex, manifest.pages.count - 1)
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func deletePages(at offsets: IndexSet) async {
        guard !offsets.isEmpty else { return }
        guard manifest.pages.count > offsets.count else {
            lastError = "A notebook needs at least one page."
            return
        }

        let ids = offsets
            .filter { manifest.pages.indices.contains($0) }
            .map { manifest.pages[$0].id }

        for id in ids {
            do {
                manifest = try await store.removePage(id, notebookID: manifest.id)
                forget(id)
            } catch {
                lastError = error.localizedDescription
                break
            }
        }

        currentPageIndex = min(currentPageIndex, max(manifest.pages.count - 1, 0))
    }

    @MainActor
    func movePages(from source: IndexSet, to destination: Int) async {
        var pages = manifest.pages
        pages.move(fromOffsets: source, toOffset: destination)
        manifest.pages = pages

        do {
            manifest = try await store.savePages(pages, notebookID: manifest.id)
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func setBackground(_ background: PageBackground) async {
        guard let page = currentPage else { return }
        do {
            manifest = try await store.setBackground(
                background,
                pageID: page.id,
                notebookID: manifest.id
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func forget(_ pageID: UUID) {
        saveTasks[pageID]?.cancel()
        saveTasks[pageID] = nil
        drawingCache[pageID] = nil
        loadedPages.remove(pageID)
    }
}
