import Foundation

/// Bookmark-backed access to the folder the user picked for sync.
///
/// A folder chosen through the system document picker is security-scoped. Its
/// bookmark is stored in `UserDefaults`, and every use of the resolved folder
/// must be wrapped in `startAccessingSecurityScopedResource()`.
///
/// On iOS the picker's grant lives in the bookmark created while access is
/// held, so no extra option is needed (`.withSecurityScope` is macOS-only).
enum SyncFolder {
    static let bookmarkKey = "inkwell.syncFolderBookmark"
    static let nameKey = "inkwell.syncFolderName"

    static var name: String? {
        UserDefaults.standard.string(forKey: nameKey)
    }

    static var isConfigured: Bool {
        UserDefaults.standard.data(forKey: bookmarkKey) != nil
    }

    /// Saves a bookmark for a folder the user just picked. Call this while the
    /// folder's scope is active.
    static func save(_ url: URL) throws {
        let bookmark = try url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: nameKey)
    }

    static func resolve() -> URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else {
            return nil
        }

        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }

        // A stale bookmark still points at the folder; the next save refreshes
        // it, and a deleted folder simply fails to open.
        return url
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }
}
