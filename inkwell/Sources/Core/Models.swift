import Foundation

enum NotebookSchema {
    static let current = 4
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

/// One audio recording attached to a page.
///
/// Schema 4 keeps every recording on a page. Schema 3 kept a single
/// `audioPath` per page and replaced it whenever you recorded again. The clip
/// id also names the files: `audio/<clipID>.m4a` and
/// `audio/<clipID>.timeline.json`.
struct AudioClip: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var path: String
    var duration: TimeInterval
    var createdAt: Date?

    init(
        id: UUID = UUID(),
        path: String,
        duration: TimeInterval,
        createdAt: Date? = Date()
    ) {
        self.id = id
        self.path = path
        self.duration = duration
        self.createdAt = createdAt
    }
}

struct PageRef: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var background: PageBackground
    var drawingPath: String
    var pdfPath: String?
    var pdfPageIndex: Int?
    var audioClips: [AudioClip]

    init(
        id: UUID = UUID(),
        background: PageBackground = .blank,
        pdfPath: String? = nil,
        pdfPageIndex: Int? = nil,
        audioClips: [AudioClip] = []
    ) {
        self.id = id
        self.background = background
        self.drawingPath = "pages/\(id.uuidString).drawing"
        self.pdfPath = pdfPath
        self.pdfPageIndex = pdfPageIndex
        self.audioClips = audioClips
    }

    var hasPDF: Bool {
        pdfPath != nil && pdfPageIndex != nil
    }

    var hasAudio: Bool {
        !audioClips.isEmpty
    }

    var totalAudioDuration: TimeInterval {
        audioClips.reduce(0) { $0 + $1.duration }
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id
        case background
        case drawingPath
        case pdfPath
        case pdfPageIndex
        case audioClips
        // Schema 3 keys, kept so older notebooks still decode.
        case audioPath
        case audioDuration
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let id = try container.decode(UUID.self, forKey: .id)
        self.id = id
        self.background = try container.decodeIfPresent(
            PageBackground.self,
            forKey: .background
        ) ?? .blank
        self.drawingPath = try container.decodeIfPresent(
            String.self,
            forKey: .drawingPath
        ) ?? "pages/\(id.uuidString).drawing"
        self.pdfPath = try container.decodeIfPresent(String.self, forKey: .pdfPath)
        self.pdfPageIndex = try container.decodeIfPresent(Int.self, forKey: .pdfPageIndex)

        if let clips = try container.decodeIfPresent([AudioClip].self, forKey: .audioClips) {
            self.audioClips = clips
        } else if let legacyPath = try container.decodeIfPresent(String.self, forKey: .audioPath) {
            // Schema 3 named the only clip after the page, so reusing the page
            // id keeps the existing .m4a and .timeline.json reachable.
            self.audioClips = [
                AudioClip(
                    id: id,
                    path: legacyPath,
                    duration: try container.decodeIfPresent(
                        TimeInterval.self,
                        forKey: .audioDuration
                    ) ?? 0,
                    createdAt: nil
                )
            ]
        } else {
            self.audioClips = []
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(background, forKey: .background)
        try container.encode(drawingPath, forKey: .drawingPath)
        try container.encodeIfPresent(pdfPath, forKey: .pdfPath)
        try container.encodeIfPresent(pdfPageIndex, forKey: .pdfPageIndex)
        try container.encode(audioClips, forKey: .audioClips)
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
