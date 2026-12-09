import Foundation

enum NotebookSchema {
    static let current = 3
}

enum PageBackground: String, Codable, CaseIterable, Hashable, Sendable {
    case blank
    case lined
    case grid

    var displayName: String {
        switch self {
        case .blank: return "Blank"
        case .lined: return "Lined"
        case .grid: return "Grid"
        }
    }
}

struct PageRef: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var background: PageBackground
    var drawingPath: String
    var pdfPath: String?
    var pdfPageIndex: Int?
    var audioPath: String?
    var audioDuration: TimeInterval?

    init(
        id: UUID = UUID(),
        background: PageBackground = .blank,
        pdfPath: String? = nil,
        pdfPageIndex: Int? = nil,
        audioPath: String? = nil,
        audioDuration: TimeInterval? = nil
    ) {
        self.id = id
        self.background = background
        self.drawingPath = "pages/\(id.uuidString).drawing"
        self.pdfPath = pdfPath
        self.pdfPageIndex = pdfPageIndex
        self.audioPath = audioPath
        self.audioDuration = audioDuration
    }

    var hasPDF: Bool {
        pdfPath != nil && pdfPageIndex != nil
    }

    var hasAudio: Bool {
        audioPath != nil
    }
}

struct NotebookManifest: Codable, Identifiable, Hashable, Sendable {
    var schemaVersion: Int
    var id: UUID
    var title: String
    var createdAt: Date
    var modifiedAt: Date
    var pages: [PageRef]

    init(title: String, id: UUID = UUID(), createdAt: Date = Date()) {
        self.schemaVersion = NotebookSchema.current
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.modifiedAt = createdAt
        self.pages = [PageRef()]
    }
}
