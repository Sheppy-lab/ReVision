// Temporary, added to TourTests.swift. On visionOS 26, which way of declaring the space brings the room back after a video that was all
// around, whether the remote or the Digital Crown ended that? The app's log says.
extension TourTests {
    @MainActor func test7Remedies() {
        let way = ProcessInfo.processInfo.environment["WAY"] ?? ""
        let app = launch()
        let visits = [("Swimming", false), ("Sunset", false), ("Swimming", true), ("Sunset", false), ("Sunset", false)]
        for (index, (title, endsWithCrown)) in visits.enumerated() {
            _ = enterTheater(with: title, in: app)
            picture("\(way)-\(index)-\(title)-\(endsWithCrown ? "crown" : "leave")", after: 7)
            if endsWithCrown { XCUIDevice.shared.press(.home) } else { anything("Leave theater", in: app).tap() }
            for _ in 0..<12 where !card("Sunset", in: app).exists {
                if back(in: app).waitForExistence(timeout: 20) { back(in: app).tap() } else { app.otherElements["Video"].firstMatch.tap() }
                _ = card("Sunset", in: app).waitForExistence(timeout: 3)
            }
        }
    }
}
