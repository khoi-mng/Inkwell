import Foundation

enum StorageLocation {
    static func notebooksRoot() -> URL {
        let fileManager = FileManager.default
        let base: URL

        #if targetEnvironment(macCatalyst)
        base = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        #else
        base = (try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        #endif

        let root = base.appendingPathComponent("Notebooks", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
}
