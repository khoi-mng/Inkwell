import CoreGraphics
import Foundation
import PencilKit

/// Stable fingerprint for a PencilKit stroke.
///
/// PencilKit does not timestamp individual strokes, so the recorder diffs the
/// drawing after every change and assigns the audio clock's current time to
/// each stroke it has not seen before. The fingerprint has to survive an app
/// relaunch (Swift's `Hasher` is randomized per process), so this is a small
/// deterministic FNV-1a over the stroke geometry.
enum StrokeKey {
    static func key(for stroke: PKStroke) -> String {
        var hasher = StableHasher()
        hasher.mix(stroke.transform.a)
        hasher.mix(stroke.transform.b)
        hasher.mix(stroke.transform.c)
        hasher.mix(stroke.transform.d)
        hasher.mix(stroke.transform.tx)
        hasher.mix(stroke.transform.ty)

        for point in stroke.path {
            hasher.mix(point.location.x)
            hasher.mix(point.location.y)
            hasher.mix(point.size.width)
            hasher.mix(point.size.height)
            hasher.mix(point.opacity)
            hasher.mix(point.force)
            hasher.mix(point.azimuth)
            hasher.mix(point.altitude)
        }

        return String(hasher.value, radix: 16)
    }

    static func keys(in drawing: PKDrawing) -> Set<String> {
        Set(drawing.strokes.map { key(for: $0) })
    }
}

private struct StableHasher {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func mix(_ number: CGFloat) {
        mix(Double(number))
    }

    mutating func mix(_ number: Double) {
        mix(number.bitPattern)
    }

    mutating func mix(_ bits: UInt64) {
        value ^= bits
        value = value &* 0x0000_0100_0000_01b3
    }
}

/// One recorded page: audio time → the strokes that existed at that time.
struct StrokeTimeline: Codable, Sendable {
    struct Event: Codable, Sendable {
        var time: TimeInterval
        var key: String
    }

    var version: Int
    var events: [Event]

    init(events: [Event] = []) {
        self.version = 1
        self.events = events.sorted { $0.time < $1.time }
    }

    /// First appearance of each stroke. If a stroke is seen twice, the
    /// earliest time wins.
    func timesByKey() -> [String: TimeInterval] {
        var result: [String: TimeInterval] = [:]
        for event in events {
            if let existing = result[event.key] {
                result[event.key] = min(existing, event.time)
            } else {
                result[event.key] = event.time
            }
        }
        return result
    }
}
