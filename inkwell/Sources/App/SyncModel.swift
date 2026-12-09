import Foundation
import Observation

/// Drives folder sync from the library screen.
///
/// Sync only runs while the library is on screen, so no notebook is being
/// edited while its files are copied.
@Observable
final class SyncModel {
    private(set) var isSyncing = false
    private(set) var folderName: String? = SyncFolder.name
    private(set) var lastError: String?
    private(set) var lastSync: Date?

    var isConfigured: Bool { folderName != nil }

    @MainActor
    func refresh() {
        folderName = SyncFolder.name
    }

    @MainActor
    func report(_ message: String) {
        lastError = message
    }

    /// Saves a bookmark for the picked folder and mirrors once.
    @MainActor
    func useFolder(_ url: URL) async {
        lastError = nil

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            try SyncFolder.save(url)
            folderName = SyncFolder.name
            await syncNow()
        } catch {
            lastError = "Could not use that folder: \(error.localizedDescription)"
        }
    }

    @MainActor
    func syncNow() async {
        guard !isSyncing else { return }
        guard let folder = SyncFolder.resolve() else {
            lastError = "Choose a sync folder first."
            return
        }

        let localRoot = StorageLocation.notebooksRoot()
        let scoped = folder.startAccessingSecurityScopedResource()
        isSyncing = true

        defer {
            if scoped { folder.stopAccessingSecurityScopedResource() }
            isSyncing = false
        }

        do {
            _ = try await Task.detached(priority: .utility) {
                try NotebookMirror.mirror(localRoot: localRoot, sharedRoot: folder)
            }.value
            lastSync = Date()
            lastError = nil
        } catch {
            lastError = "Sync failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    func stopSyncing() {
        SyncFolder.forget()
        folderName = nil
        lastSync = nil
        lastError = nil
    }
}
