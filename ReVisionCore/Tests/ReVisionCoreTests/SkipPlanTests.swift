import Testing

@testable import ReVisionCore

struct SkipPlanTests {
    let segments = [
        SkipSegment(start: 100, end: 130, category: .sponsor),
        SkipSegment(start: 0, end: 10, category: .intro),
        SkipSegment(start: 129, end: 160, category: .selfpromo),
        SkipSegment(start: 200, end: 200.4, category: .sponsor),
    ]

    @Test func skipsOnlyWhatWasAskedFor() {
        let plan = SkipPlan(segments: segments, skipping: [.sponsor])
        #expect(plan.segments == [segments[0]])  // and nothing under a second
        #expect(plan.segment(at: 99.9) == nil)
        #expect(plan.segment(at: 100)?.end == 130)
        #expect(plan.segment(at: 129.8) == nil)
        #expect(plan.segment(at: 5) == nil)
        #expect(SkipPlan(segments: segments, skipping: []).segments.isEmpty)
    }

    @Test func joinsOverlaps() {
        let plan = SkipPlan(segments: segments, skipping: [.sponsor, .selfpromo, .intro])
        #expect(plan.segments.map(\.start) == [0, 100])
        #expect(plan.segment(at: 101)?.end == 160)
    }

    @Test func aKeptSegmentPlays() {
        var plan = SkipPlan(segments: segments, skipping: [.sponsor, .intro])
        plan.keep(plan.segment(at: 110)!)
        #expect(plan.segment(at: 110) == nil)
        #expect(plan.segment(at: 5) != nil)
    }
}
