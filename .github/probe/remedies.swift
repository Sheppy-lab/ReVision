// Temporary, added to TourTests.swift. On visionOS 26, which way of declaring the space brings the room back after a video that was all
// around, whether the remote or the Digital Crown ended that? The app's log says.
extension TourTests {
    @MainActor func test7Remedies() {
        let way = ProcessInfo.processInfo.environment["WAY"] ?? ""
        let app = launch()
        if way == "asis" {
            // Is it the same after surroundings that hide the room?
            XCTAssert(anything("Surroundings", in: app).waitForExistence(timeout: 300))
            for (index, choice) in ["Stars", "Dimmed room", "Stars", "Dimmed room"].enumerated() {
                choose(choice, in: app)
                picture("\(way)-library-\(index)-\(choice)", after: 7)
                if choice == "Stars" { XCUIDevice.shared.press(.home) } else { choose("Off", in: app) }
                Thread.sleep(forTimeInterval: 5)
                // The Digital Crown can also take the app to the background.
                if !anything("Surroundings", in: app).exists { app.activate() }
            }
        }
        var visits = [("Swimming", true), ("Sunset", false), ("Alone", true), ("Sunset", true), ("Sunset", false)]
        if way == "asis" { visits = [("Swimming", false), ("Sunset", false)] + visits }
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
