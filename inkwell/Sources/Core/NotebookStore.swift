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

    // MARK: - Notebooks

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
        var manifest = try readManifest(in: packageURL(for: id))
        manifest.title = title
        return try persist(manifest, notebookID: id)
    }

    func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: packageURL(for: id))
    }

    // MARK: - Pages

    func insertPage(_ page: PageRef, notebookID: UUID, after pageID: UUID?) throws -> NotebookManifest {
        try insertPages([page], notebookID: notebookID, after: pageID)
    }

    func insertPages(_ pages: [PageRef], notebookID: UUID, after pageID: UUID?) throws -> NotebookManifest {
        guard !pages.isEmpty else {
            return try readManifest(in: packageURL(for: notebookID))
        }

        var manifest = try readManifest(in: packageURL(for: notebookID))

        let index: Int
        if let pageID, let existing = manifest.pages.firstIndex(where: { $0.id == pageID }) {
            index = existing + 1
        } else {
            index = manifest.pages.count
        }
        manifest.pages.insert(contentsOf: pages, at: index)

        try FileManager.default.createDirectory(
            at: pagesURL(for: notebookID),
            withIntermediateDirectories: true
        )
        return try persist(manifest, notebookID: notebookID)
    }

    func removePage(_ pageID: UUID, notebookID: UUID) throws -> NotebookManifest {
        var manifest = try readManifest(in: packageURL(for: notebookID))

        // Delete the assets of the page being removed, including every
        // recording it owns.
        if let page = manifest.pages.first(where: { $0.id == pageID }) {
            for clip in page.audioClips {
                deleteAudio(notebookID: notebookID, clipID: clip.id)
            }
        }

        manifest.pages.removeAll { $0.id == pageID }
        if manifest.pages.isEmpty {
            manifest.pages = [PageRef()]
        }

        try? FileManager.default.removeItem(
            at: pagesURL(for: notebookID).appendingPathComponent("\(pageID.uuidString).drawing")
        )
        return try persist(manifest, notebookID: notebookID)
    }

    func setBackground(_ background: PageBackground, pageID: UUID, notebookID: UUID) throws -> NotebookManifest {
        var manifest = try readManifest(in: packageURL(for: notebookID))
        guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else {
            return manifest
        }
        manifest.pages[index].background = background
        return try persist(manifest, notebookID: notebookID)
    }

    func savePages(_ pages: [PageRef], notebookID: UUID) throws -> NotebookManifest {
        var manifest = try readManifest(in: packageURL(for: notebookID))
        manifest.pages = pages
        return try persist(manifest, notebookID: notebookID)
    }

    // MARK: - PDF assets

    /// Copies an imported PDF into the notebook package and returns its
    /// notebook-relative path. One asset can back many pages.
    func addPDFAsset(_ data: Data, notebookID: UUID, assetID: UUID) throws -> String {
        let relativePath = "pdf/\(assetID.uuidString).pdf"
        let url = assetURL(notebookID: notebookID, relativePath: relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return relativePath
    }

    nonisolated func assetURL(notebookID: UUID, relativePath: String) -> URL {
        packageURL(for: notebookID).appendingPathComponent(relativePath)
    }

    // MARK: - Audio

    nonisolated func clipURL(notebookID: UUID, clipID: UUID) -> URL {
        packageURL(for: notebookID)
            .appendingPathComponent("audio", isDirectory: true)
            .appendingPathComponent("\(clipID.uuidString).m4a")
    }

    nonisolated func timelineURL(notebookID: UUID, clipID: UUID) -> URL {
        packageURL(for: notebookID)
            .appendingPathComponent("audio", isDirectory: true)
            .appendingPathComponent("\(clipID.uuidString).timeline.json")
    }

    /// Moves a finished recording from the temporary directory into the
    /// notebook package and returns its notebook-relative path.
    func saveAudioFile(_ source: URL, notebookID: UUID, clipID: UUID) throws -> String {
        let destination = clipURL(notebookID: notebookID, clipID: clipID)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let data = try Data(contentsOf: source)
        try data.write(to: destination, options: .atomic)
        try? FileManager.default.removeItem(at: source)

        return "audio/\(clipID.uuidString).m4a"
    }

    func saveTimeline(_ timeline: StrokeTimeline, notebookID: UUID, clipID: UUID) throws {
        let url = timelineURL(notebookID: notebookID, clipID: clipID)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(timeline)
        try data.write(to: url, options: .atomic)
    }

    func loadTimeline(notebookID: UUID, clipID: UUID) throws -> StrokeTimeline? {
        let url = timelineURL(notebookID: notebookID, clipID: clipID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try decoder.decode(StrokeTimeline.self, from: data)
    }

    func deleteAudio(notebookID: UUID, clipID: UUID) {
        try? FileManager.default.removeItem(
            at: clipURL(notebookID: notebookID, clipID: clipID)
        )
        try? FileManager.default.removeItem(
            at: timelineURL(notebookID: notebookID, clipID: clipID)
        )
    }

    /// Appends a recording to a page. Recordings are never replaced, so
    /// recording again keeps the earlier clips.
    func addAudioClip(
        _ clip: AudioClip,
        pageID: UUID,
        notebookID: UUID
    ) throws -> NotebookManifest {
        var manifest = try readManifest(in: packageURL(for: notebookID))
        guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else {
            return manifest
        }
        manifest.pages[index].audioClips.append(clip)
        return try persist(manifest, notebookID: notebookID)
    }

    func removeAudioClip(
        _ clipID: UUID,
        pageID: UUID,
        notebookID: UUID
    ) throws -> NotebookManifest {
        deleteAudio(notebookID: notebookID, clipID: clipID)

        var manifest = try readManifest(in: packageURL(for: notebookID))
        guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else {
            return manifest
        }
        manifest.pages[index].audioClips.removeAll { $0.id == clipID }
        return try persist(manifest, notebookID: notebookID)
    }

    // MARK: - Drawings

    func saveDrawing(notebookID: UUID, pageID: UUID, data: Data) throws {
        let directory = pagesURL(for: notebookID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: drawingURL(notebookID: notebookID, pageID: pageID), options: .atomic)
    }

    func loadDrawing(notebookID: UUID, pageID: UUID) throws -> Data? {
        let url = drawingURL(notebookID: notebookID, pageID: pageID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    // MARK: - Private

    private func pagesURL(for notebookID: UUID) -> URL {
        packageURL(for: notebookID).appendingPathComponent("pages", isDirectory: true)
    }

    private func drawingURL(notebookID: UUID, pageID: UUID) -> URL {
        pagesURL(for: notebookID).appendingPathComponent("\(pageID.uuidString).drawing")
    }

    private func persist(_ manifest: NotebookManifest, notebookID: UUID) throws -> NotebookManifest {
        var updated = manifest
        updated.schemaVersion = NotebookSchema.current
        updated.modifiedAt = Date()
        try write(updated, to: packageURL(for: notebookID))
        return updated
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

    private nonisolated func packageURL(for id: UUID) -> URL {
        root.appendingPathComponent("\(id.uuidString).nb", isDirectory: true)
    }
}
