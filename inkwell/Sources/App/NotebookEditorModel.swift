import Foundation
import Observation
import SwiftUI

/// Editing state for a single notebook: current page, tool, cached drawings.
@Observable
final class NotebookEditorModel {
    private(set) var manifest: NotebookManifest
    private(set) var lastError: String?

    var currentPageIndex: Int = 0
    var tool = InkTool()

    private let store: NotebookStore
    private var drawingCache: [UUID: Data] = [:]
    private var loadedPages: Set<UUID> = []
    private var saveTasks: [UUID: Task<Void, Never>] = [:]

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

    func ensureLoaded(_ page: PageRef) async {
        guard !loadedPages.contains(page.id) else { return }
        loadedPages.insert(page.id)
        do {
            drawingCache[page.id] = try await store.loadDrawing(
                notebookID: manifest.id,
                pageID: page.id
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    func goToPage(_ index: Int) {
        guard manifest.pages.indices.contains(index) else { return }
        currentPageIndex = index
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

    // MARK: - Pages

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
