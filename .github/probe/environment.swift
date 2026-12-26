// Temporary, added to TourTests.swift. Does the theater open in the right style, whatever was there before and however that ended?
// The app's log says.
extension TourTests {
    @MainActor func test7Styles() {
        let app = launch()
        // What to watch, the surroundings to pick, and whether the Digital Crown ends the visit instead of the remote.
        let visits = [
            ("Sunset", "Room", false), ("Swimming", "", false), ("Sunset", "", false), ("Sunset", "", true),
            ("Swimming", "", true), ("Sunset", "", false), ("Sunset", "", true), ("Sunset", "", false),
            ("Alone", "", true), ("Sunset", "", true), ("Sunset", "", false),
        ]
        for (index, (title, surroundings, endsWithCrown)) in visits.enumerated() {
            let options = enterTheater(with: title, in: app)
            Thread.sleep(forTimeInterval: 4)
            if !surroundings.isEmpty {
                options.tap()
                let choice = app.buttons[surroundings].firstMatch
                XCTAssert(choice.waitForExistence(timeout: 60), surroundings)
                choice.tap()
            }
            picture("\(index)-\(title)-\(endsWithCrown ? "crown" : "leave")", after: 3)
            if endsWithCrown { XCUIDevice.shared.press(.home) } else { anything("Leave theater", in: app).tap() }
            for _ in 0..<12 where !card("Sunset", in: app).exists {
                if back(in: app).waitForExistence(timeout: 20) { back(in: app).tap() } else { app.otherElements["Video"].firstMatch.tap() }
                _ = card("Sunset", in: app).waitForExistence(timeout: 3)
            }
        }
    }
}
