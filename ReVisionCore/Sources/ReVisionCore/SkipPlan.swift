import Foundation

/// A stretch of a video that viewers have marked as skippable.
public struct SkipSegment: Codable, Hashable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable {
        case sponsor, selfpromo, interaction, intro, outro
    }

    public var start: Double
    public var end: Double
    public var category: Category

    public init(start: Double, end: Double, category: Category) {
        self.start = start
        self.end = end
        self.category = category
    }
}

/// Decides when playback should jump ahead.
public struct SkipPlan: Equatable, Sendable {
    public private(set) var segments: [SkipSegment]

    public init(segments: [SkipSegment] = [], skipping categories: Set<SkipSegment.Category> = []) {
        var merged: [SkipSegment] = []
        let wanted = segments.filter { categories.contains($0.category) && $0.end - $0.start >= 1 }
        for segment in wanted.sorted(by: { $0.start < $1.start }) {
            // Joining neighbours avoids a stutter of back-to-back jumps.
            if let last = merged.last, segment.start <= last.end + 0.5 {
                merged[merged.count - 1].end = max(last.end, segment.end)
            } else {
                merged.append(segment)
            }
        }
        self.segments = merged
    }

    /// The segment playing at `time`, if it should be skipped.
    public func segment(at time: Double) -> SkipSegment? {
        // Within half a second of the end there's nothing left to gain by jumping.
        segments.first { $0.start <= time && time < $0.end - 0.5 }
    }

    /// Leaves a segment alone from now on, for someone who chose to watch it.
    public mutating func keep(_ segment: SkipSegment) {
        segments.removeAll { $0 == segment }
    }
}
