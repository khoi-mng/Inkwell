import Foundation

enum NotebookStoreError: LocalizedError {
    case missingManifest(String)

    var errorDescription: String? {
        switch self {
        case .missingManifest(let path):
            return "No manifest.json found at \(path)."
        }
    }
}

actor NotebookStore {
    static let shared = NotebookStore(root: StorageLocation.notebooksRoot())

    private let root: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(root: URL) {
        self.root = root

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func loadAll() throws -> [NotebookManifest] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        return entries
            .filter { $0.pathExtension == "nb" }
            .compactMap { try? readManifest(in: $0) }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    func create(title: String) throws -> NotebookManifest {
        let manifest = NotebookManifest(title: title)
        let package = packageURL(for: manifest.id)
        try FileManager.default.createDirectory(
            at: package.appendingPathComponent("pages", isDirectory: true),
            withIntermediateDirectories: true
        )
        try write(manifest, to: package)
        return manifest
    }

    func rename(id: UUID, to title: String) throws -> NotebookManifest {
        let package = packageURL(for: id)
        var manifest = try readManifest(in: package)
        manifest.title = title
        manifest.modifiedAt = Date()
        try write(manifest, to: package)
        return manifest
    }

    func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: packageURL(for: id))
    }

    private func readManifest(in package: URL) throws -> NotebookManifest {
        let url = package.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NotebookStoreError.missingManifest(url.path)
        }
        let data = try Data(contentsOf: url)
        return try decoder.decode(NotebookManifest.self, from: data)
    }

    private func write(_ manifest: NotebookManifest, to package: URL) throws {
        let data = try encoder.encode(manifest)
        try data.write(to: package.appendingPathComponent("manifest.json"), options: [.atomic])
    }

    private func packageURL(for id: UUID) -> URL {
        root.appendingPathComponent("\(id.uuidString).nb", isDirectory: true)
    }
}
