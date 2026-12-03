import Foundation
import Observation

@Observable
final class LibraryModel {
    private(set) var notebooks: [NotebookManifest] = []
    private(set) var lastError: String?

    private let store: NotebookStore

    init(store: NotebookStore = .shared) {
        self.store = store
    }

    @MainActor
    func reload() async {
        do {
            notebooks = try await store.loadAll()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func create(title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await store.create(title: trimmed)
            await reload()
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func rename(_ notebook: NotebookManifest, to title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != notebook.title else { return }
        do {
            _ = try await store.rename(id: notebook.id, to: trimmed)
            await reload()
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func delete(_ notebook: NotebookManifest) async {
        do {
            try await store.delete(id: notebook.id)
            await reload()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
