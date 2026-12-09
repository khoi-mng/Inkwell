import AVFAudio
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

    // Audio recording / playback state.
    private(set) var isRecording = false
    private(set) var recordingSeconds: TimeInterval = 0
    private(set) var isPlaying = false
    private(set) var playbackSeconds: TimeInterval = 0
    private(set) var playbackDuration: TimeInterval = 0
    /// Non-nil while playback is active. Contains only the strokes revealed so
    /// far; the live canvas is hidden underneath.
    private(set) var replayDrawing: PKDrawing?
    /// Recording currently loaded in the player (playing or paused).
    private(set) var playbackClipID: UUID?

    var isPlaybackActive: Bool { replayDrawing != nil }

    /// True when this recording is the one in the player, playing or paused.
    func isActiveClip(_ clip: AudioClip) -> Bool {
        playbackClipID == clip.id
    }

    private let store: NotebookStore
    private var drawingCache: [UUID: Data] = [:]
    private var loadedPages: Set<UUID> = []
    private var saveTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var pdfDocuments: [String: PDFDocument] = [:]

    @ObservationIgnored private var audioRecorder: AVAudioRecorder?
    @ObservationIgnored private var recordingTimer: Timer?
    private var isPreparingRecording = false
    private var recordingPageID: UUID?
    private var recordingTempURL: URL?
    private var recordingPreviousKeys: Set<String> = []
    private var recordingEvents: [StrokeTimeline.Event] = []

    @ObservationIgnored private var audioPlayer: AVAudioPlayer?
    @ObservationIgnored private var playbackTimer: Timer?
    private var isPreparingPlayback = false
    private var playbackPageID: UUID?
    private var playbackTimes: [String: TimeInterval] = [:]
    private var playbackStrokes: [(key: String, stroke: PKStroke)] = []
    private var replayVisibleCount = -1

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
        if index != currentPageIndex {
            if isRecording {
                Task { await stopRecording() }
            }
            stopPlayback()
        }
        currentPageIndex = index
        // Persist the page we just left instead of waiting for its debounce.
        Task { await flushDrawings() }
    }

    // MARK: - Ink

    func updateDrawing(_ data: Data, for pageID: UUID) {
        drawingCache[pageID] = data
        loadedPages.insert(pageID)
        noteRecordingStrokeChange(data, pageID: pageID)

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

    // MARK: - Audio

    @MainActor
    func startRecording() async {
        guard !isRecording, !isPreparingRecording, let page = currentPage else { return }
        isPreparingRecording = true
        defer { isPreparingRecording = false }

        lastError = nil
        stopPlayback()

        guard await AudioPermission.request() else {
            lastError = "Microphone access is off. Enable it in Settings → Inkwell."
            return
        }
        guard currentPage?.id == page.id else { return }

        // Read the existing drawing before the recorder starts so no stroke can
        // slip between `record()` and the first timeline snapshot.
        var data = drawingCache[page.id]
        if data == nil {
            data = try? await store.loadDrawing(
                notebookID: manifest.id,
                pageID: page.id
            )
        }
        guard currentPage?.id == page.id else { return }
        let previousKeys: Set<String>
        if let data, let drawing = try? PKDrawing(data: data) {
            previousKeys = StrokeKey.keys(in: drawing)
        } else {
            previousKeys = []
        }

        do {
            let session = AVAudioSession.sharedInstance()
            // Session configuration is best-effort: Mac Catalyst and some
            // routes reject it even though recording itself works.
            try? session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth]
            )
            try? session.setActive(true)

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("inkwell-\(page.id.uuidString)-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)

            guard recorder.record() else {
                try? FileManager.default.removeItem(at: url)
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                lastError = "Could not start recording."
                return
            }

            audioRecorder = recorder
            recordingTempURL = url
            recordingPageID = page.id
            recordingSeconds = 0
            recordingEvents = []
            recordingPreviousKeys = previousKeys
            isRecording = true

            recordingTimer?.invalidate()
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let recorder = self.audioRecorder else { return }
                self.recordingSeconds = recorder.currentTime
            }
        } catch {
            audioRecorder?.stop()
            audioRecorder = nil
            recordingTempURL = nil
            recordingPageID = nil
            isRecording = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            lastError = "Could not start recording: \(error.localizedDescription)"
        }
    }

    @MainActor
    func stopRecording() async {
        guard isRecording else { return }

        recordingTimer?.invalidate()
        recordingTimer = nil

        let duration = audioRecorder?.currentTime ?? recordingSeconds
        audioRecorder?.stop()
        audioRecorder = nil
        isRecording = false
        recordingSeconds = 0

        let pageID = recordingPageID
        let tempURL = recordingTempURL
        let events = recordingEvents
        recordingPageID = nil
        recordingTempURL = nil
        recordingEvents = []
        recordingPreviousKeys = []

        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )

        guard let pageID, let tempURL else { return }

        // Measure the finished file as well: `currentTime` is what the UI
        // showed, but the file is the source of truth.
        let fileDuration = (try? AVAudioPlayer(contentsOf: tempURL))?.duration ?? 0
        let clipDuration = max(duration, fileDuration)

        // A tap on record followed by leaving the page should not add an
        // empty clip to the page.
        if clipDuration < 0.5 {
            try? FileManager.default.removeItem(at: tempURL)
            return
        }

        do {
            let clipID = UUID()
            let relativePath = try await store.saveAudioFile(
                tempURL,
                notebookID: manifest.id,
                clipID: clipID
            )
            try await store.saveTimeline(
                StrokeTimeline(events: events),
                notebookID: manifest.id,
                clipID: clipID
            )
            let clip = AudioClip(
                id: clipID,
                path: relativePath,
                duration: clipDuration,
                createdAt: Date()
            )
            manifest = try await store.addAudioClip(
                clip,
                pageID: pageID,
                notebookID: manifest.id
            )
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            lastError = "Could not save the recording: \(error.localizedDescription)"
        }
    }

    @MainActor
    func deleteClip(_ clip: AudioClip) async {
        guard let page = currentPage,
              page.audioClips.contains(where: { $0.id == clip.id })
        else { return }

        if playbackClipID == clip.id {
            stopPlayback()
        }

        do {
            manifest = try await store.removeAudioClip(
                clip.id,
                pageID: page.id,
                notebookID: manifest.id
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func deleteAllRecordings() async {
        guard let clips = currentPage?.audioClips, !clips.isEmpty else { return }
        if isRecording { await stopRecording() }
        stopPlayback()

        for clip in clips {
            do {
                guard let page = currentPage else { break }
                manifest = try await store.removeAudioClip(
                    clip.id,
                    pageID: page.id,
                    notebookID: manifest.id
                )
            } catch {
                lastError = error.localizedDescription
                break
            }
        }
    }

    /// Starts (or resumes) one recording. Without a clip id the newest clip on
    /// the page plays.
    @MainActor
    func startPlayback(clipID: UUID? = nil) async {
        guard !isRecording, !isPreparingPlayback, let page = currentPage else { return }

        let requested = clipID.flatMap { id in page.audioClips.first { $0.id == id } }
        guard let clip = requested ?? page.audioClips.last else { return }

        // Changing clips while another one is loaded: stop it first.
        if let current = playbackClipID, current != clip.id {
            stopPlayback()
        }

        // The same clip is already loaded: resume instead of rebuilding
        // the player and the replay drawing.
        if playbackClipID == clip.id, let player = audioPlayer {
            if player.currentTime >= player.duration - 0.05 {
                player.currentTime = 0
                playbackSeconds = 0
                updateReplayDrawing(at: 0, force: true)
            }
            player.play()
            isPlaying = true
            startPlaybackTimer()
            return
        }

        isPreparingPlayback = true
        defer { isPreparingPlayback = false }

        lastError = nil

        let url = store.assetURL(
            notebookID: manifest.id,
            relativePath: clip.path
        )
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastError = "That recording is missing from the notebook."
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()

            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default)
            try? session.setActive(true)

            var data = drawingCache[page.id]
            if data == nil {
                data = try? await store.loadDrawing(
                    notebookID: manifest.id,
                    pageID: page.id
                )
            }
            let drawing = data.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()

            let timeline = (try? await store.loadTimeline(
                notebookID: manifest.id,
                clipID: clip.id
            )) ?? StrokeTimeline()

            guard currentPage?.id == page.id else {
                stopPlayback()
                return
            }

            playbackTimes = timeline.timesByKey()
            playbackStrokes = drawing.strokes.map {
                (key: StrokeKey.key(for: $0), stroke: $0)
            }
            playbackPageID = page.id
            playbackClipID = clip.id
            playbackDuration = max(player.duration, clip.duration)
            playbackSeconds = 0
            audioPlayer = player
            replayVisibleCount = -1
            updateReplayDrawing(at: 0)

            guard player.play() else {
                stopPlayback()
                lastError = "Could not play the recording."
                return
            }
            isPlaying = true
            startPlaybackTimer()
        } catch {
            stopPlayback()
            lastError = "Could not play the recording: \(error.localizedDescription)"
        }
    }

    func togglePlayback() {
        if isPlaying {
            pausePlayback()
        } else if isPlaybackActive, let player = audioPlayer {
            if player.currentTime >= player.duration - 0.05 {
                player.currentTime = 0
                playbackSeconds = 0
                updateReplayDrawing(at: 0, force: true)
            }
            player.play()
            isPlaying = true
            startPlaybackTimer()
        } else {
            Task { await startPlayback() }
        }
    }

    func pausePlayback() {
        guard isPlaying else { return }
        audioPlayer?.pause()
        isPlaying = false
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        playbackSeconds = 0
        playbackDuration = 0
        playbackPageID = nil
        playbackClipID = nil
        playbackTimes = [:]
        playbackStrokes = []
        replayVisibleCount = -1
        replayDrawing = nil

        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }

    func seekPlayback(to time: TimeInterval) {
        guard let player = audioPlayer else { return }
        let clamped = min(max(time, 0), max(player.duration, 0))
        player.currentTime = clamped
        playbackSeconds = clamped
        updateReplayDrawing(at: clamped, force: true)
    }

    private func noteRecordingStrokeChange(_ data: Data, pageID: UUID) {
        guard isRecording,
              recordingPageID == pageID,
              let drawing = try? PKDrawing(data: data) else { return }

        let keys = StrokeKey.keys(in: drawing)
        let added = keys.subtracting(recordingPreviousKeys)
        if !added.isEmpty {
            let time = audioRecorder?.currentTime ?? recordingSeconds
            recordingEvents.append(contentsOf: added.map {
                StrokeTimeline.Event(time: time, key: $0)
            })
        }
        recordingPreviousKeys = keys
    }

    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tickPlayback()
        }
    }

    private func tickPlayback() {
        guard let player = audioPlayer else { return }
        playbackSeconds = player.currentTime
        updateReplayDrawing(at: player.currentTime)

        if !player.isPlaying, player.currentTime >= player.duration - 0.05 {
            stopPlayback()
        }
    }

    private func updateReplayDrawing(at time: TimeInterval, force: Bool = false) {
        let visible = playbackStrokes.compactMap { item -> PKStroke? in
            guard let eventTime = playbackTimes[item.key] else {
                // Strokes that predate the recording are always visible.
                return item.stroke
            }
            return eventTime <= time + 0.001 ? item.stroke : nil
        }

        // Long pauses in speech would otherwise rebuild the same drawing ten
        // times a second.
        if !force, visible.count == replayVisibleCount { return }
        replayVisibleCount = visible.count
        replayDrawing = PKDrawing(strokes: visible)
    }

    // MARK: - PDF

    @MainActor
    func importPDF(from url: URL) async {
        if isRecording { await stopRecording() }
        stopPlayback()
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
        if isRecording { await stopRecording() }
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
        if isRecording { await stopRecording() }
        stopPlayback()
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
        if isRecording { await stopRecording() }
        stopPlayback()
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
        if isRecording { await stopRecording() }
        stopPlayback()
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
        if isRecording { await stopRecording() }
        stopPlayback()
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

    deinit {
        recordingTimer?.invalidate()
        playbackTimer?.invalidate()
        audioRecorder?.stop()
        audioPlayer?.stop()
    }
}
