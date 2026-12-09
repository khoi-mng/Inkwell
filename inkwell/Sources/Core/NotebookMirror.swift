import Foundation

/// Two-way mirror between the local notebook root and the shared sync folder.
///
/// Conflict policy (v1):
/// - A notebook that exists on one side only is copied over.
/// - A page that exists on both sides keeps the drawing with the newer
///   modification date; the whole page (background, PDF index) follows that
///   drawing. Ink is never merged stroke by stroke.
/// - Recordings and PDF assets are append-only, so pages keep the union of
///   both sides and any missing file is copied across.
/// - Page order and the notebook title come from the newer manifest.
/// - Pages deleted on one device come back from the other; deletions do not
///   propagate in v1.
enum NotebookMirror {
    /// Mirrors every notebook and returns how many notebooks were visited.
    static func mirror(localRoot: URL, sharedRoot: URL) throws -> Int {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: sharedRoot,
            withIntermediateDirectories: true
        )

        let ids = notebookIDs(in: localRoot).union(notebookIDs(in: sharedRoot))

        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
            let local = packageURL(id, in: localRoot)
            let shared = packageURL(id, in: sharedRoot)

            let hasLocal = fileManager.fileExists(atPath: local.path)
            let hasShared = fileManager.fileExists(atPath: shared.path)

            if hasLocal, !hasShared {
                try replaceItem(at: shared, with: local)
            } else if hasShared, !hasLocal {
                try replaceItem(at: local, with: shared)
            } else if hasLocal, hasShared {
                try merge(local: local, shared: shared)
            }
        }

        return ids.count
    }

    // MARK: - Notebook merge

    private static func merge(local: URL, shared: URL) throws {
        guard let localManifest = readManifest(at: local),
              let sharedManifest = readManifest(at: shared)
        else {
            // One side is unreadable (for example mid-download). Leave both
            // alone rather than overwriting a notebook we cannot understand.
            return
        }

        let localIsNewer = localManifest.modifiedAt >= sharedManifest.modifiedAt
        let primaryPackage = localIsNewer ? local : shared
        let secondaryPackage = localIsNewer ? shared : local
        let primaryPages = localIsNewer ? localManifest.pages : sharedManifest.pages
        let secondaryPages = localIsNewer ? sharedManifest.pages : localManifest.pages

        var mergedByID: [UUID: PageRef] = [:]

        for page in primaryPages {
            if let counterpart = secondaryPages.first(where: { $0.id == page.id }) {
                mergedByID[page.id] = try mergePage(
                    page,
                    in: primaryPackage,
                    with: counterpart,
                    in: secondaryPackage
                )
            } else {
                // The page exists only on the newer side.
                try copyPage(page, from: primaryPackage, to: secondaryPackage)
                mergedByID[page.id] = page
            }
        }

        for page in secondaryPages where mergedByID[page.id] == nil {
            try copyPage(page, from: secondaryPackage, to: primaryPackage)
            mergedByID[page.id] = page
        }

        var pages = primaryPages.compactMap { mergedByID[$0.id] }
        let included = Set(pages.map(\.id))
        pages.append(
            contentsOf: secondaryPages
                .filter { !included.contains($0.id) }
                .compactMap { mergedByID[$0.id] }
        )

        var merged = localIsNewer ? localManifest : sharedManifest
        merged.schemaVersion = NotebookSchema.current
        merged.pages = pages
        merged.modifiedAt = max(localManifest.modifiedAt, sharedManifest.modifiedAt)

        // Both sides get the same manifest, so the next sync is a no-op.
        try writeManifest(merged, to: local)
        try writeManifest(merged, to: shared)
    }

    private static func mergePage(
        _ page: PageRef,
        in pagePackage: URL,
        with counterpart: PageRef,
        in counterpartPackage: URL
    ) throws -> PageRef {
        let pageDate = modificationDate(of: drawingURL(page, in: pagePackage))
        let counterpartDate = modificationDate(
            of: drawingURL(counterpart, in: counterpartPackage)
        )

        // The newer drawing wins, and its page metadata travels with it.
        let pageWins = (pageDate ?? .distantPast) >= (counterpartDate ?? .distantPast)
        var winner = pageWins ? page : counterpart
        let winnerPackage = pageWins ? pagePackage : counterpartPackage
        let loserPackage = pageWins ? counterpartPackage : pagePackage
        let loser = pageWins ? counterpart : page

        // Ink.
        try copyIfNewer(winner.drawingPath, from: winnerPackage, to: loserPackage)

        // PDF assets are immutable once imported.
        for path in Set([winner.pdfPath, loser.pdfPath].compactMap { $0 }) {
            try copyIfMissing(path, from: winnerPackage, to: loserPackage)
            try copyIfMissing(path, from: loserPackage, to: winnerPackage)
        }

        // Recordings never change after they are saved, so keep the union.
        var clips = winner.audioClips
        var clipIDs = Set(clips.map(\.id))
        for clip in loser.audioClips where !clipIDs.contains(clip.id) {
            clips.append(clip)
            clipIDs.insert(clip.id)
        }

        for clip in clips {
            let audioPath = "audio/\(clip.id.uuidString).m4a"
            let timelinePath = "audio/\(clip.id.uuidString).timeline.json"
            try copyIfNewer(audioPath, from: winnerPackage, to: loserPackage)
            try copyIfNewer(audioPath, from: loserPackage, to: winnerPackage)
            try copyIfNewer(timelinePath, from: winnerPackage, to: loserPackage)
            try copyIfNewer(timelinePath, from: loserPackage, to: winnerPackage)
        }

        winner.audioClips = clips
        return winner
    }

    /// Copies the files of a page that only exists on one side.
    private static func copyPage(_ page: PageRef, from source: URL, to destination: URL) throws {
        try copyIfMissing(page.drawingPath, from: source, to: destination)

        if let pdfPath = page.pdfPath {
            try copyIfMissing(pdfPath, from: source, to: destination)
        }

        for clip in page.audioClips {
            try copyIfMissing(
                "audio/\(clip.id.uuidString).m4a",
                from: source,
                to: destination
            )
            try copyIfMissing(
                "audio/\(clip.id.uuidString).timeline.json",
                from: source,
                to: destination
            )
        }
    }

    // MARK: - Files

    private static func copyIfMissing(_ relativePath: String, from source: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        let sourceURL = source.appendingPathComponent(relativePath)
        let destinationURL = destination.appendingPathComponent(relativePath)

        guard fileManager.fileExists(atPath: sourceURL.path),
              !fileManager.fileExists(atPath: destinationURL.path)
        else { return }

        try replaceItem(at: destinationURL, with: sourceURL)
    }

    private static func copyIfNewer(_ relativePath: String, from source: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        let sourceURL = source.appendingPathComponent(relativePath)
        let destinationURL = destination.appendingPathComponent(relativePath)

        guard fileManager.fileExists(atPath: sourceURL.path) else { return }

        if fileManager.fileExists(atPath: destinationURL.path) {
            let sourceDate = modificationDate(of: sourceURL) ?? .distantPast
            let destinationDate = modificationDate(of: destinationURL) ?? .distantPast
            guard sourceDate > destinationDate else { return }
        }

        try replaceItem(at: destinationURL, with: sourceURL)
    }

    /// Copies a file or package into place through a temporary sibling, so a
    /// half-written file never replaces a good one.
    private static func replaceItem(at destination: URL, with source: URL) throws {
        let fileManager = FileManager.default
        let directory = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")

        do {
            try fileManager.copyItem(at: source, to: temporary)
            if fileManager.fileExists(atPath: destination.path) {
                do {
                    _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
                } catch {
                    // Some file providers refuse replaceItemAt; fall back to a
                    // plain swap.
                    try? fileManager.removeItem(at: destination)
                    try fileManager.moveItem(at: temporary, to: destination)
                }
            } else {
                try fileManager.moveItem(at: temporary, to: destination)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    private static func modificationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
    }

    // MARK: - Manifests

    private static func readManifest(at package: URL) -> NotebookManifest? {
        let url = package.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.iso8601.decode(NotebookManifest.self, from: data)
    }

    private static func writeManifest(_ manifest: NotebookManifest, to package: URL) throws {
        let data = try JSONEncoder.inkwell.encode(manifest)
        try data.write(
            to: package.appendingPathComponent("manifest.json"),
            options: .atomic
        )
    }

    // MARK: - Locations

    private static func notebookIDs(in root: URL) -> Set<UUID> {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return Set(entries.compactMap { url in
            guard url.pathExtension == "nb" else { return nil }
            return UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        })
    }

    private static func packageURL(_ id: UUID, in root: URL) -> URL {
        root.appendingPathComponent("\(id.uuidString).nb", isDirectory: true)
    }

    private static func drawingURL(_ page: PageRef, in package: URL) -> URL {
        package.appendingPathComponent(page.drawingPath)
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension JSONEncoder {
    static var inkwell: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
