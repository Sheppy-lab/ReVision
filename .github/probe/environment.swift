// Temporary, added to TourTests.swift. Does the theater open in the right style, whatever was there before? The app's log says.
extension TourTests {
    @MainActor func test7Styles() {
        let app = launch()
        let visits = [
            ("Sunset", "Room"), ("Swimming", ""), ("Sunset", "Stars"), ("Alone", ""), ("Sunset", ""), ("Swimming", ""), ("Sunset", "Room"), ("Alone", ""), ("Swimming", ""),
        ]
        for (index, (title, surroundings)) in visits.enumerated() {
            let options = enterTheater(with: title, in: app)
            Thread.sleep(forTimeInterval: 4)
            if !surroundings.isEmpty {
                options.tap()
                let choice = app.buttons[surroundings].firstMatch
                XCTAssert(choice.waitForExistence(timeout: 60), surroundings)
                choice.tap()
            }
            picture("\(index)-\(title)-\(surroundings)", after: 4)
            // Half of the time through the remote, half of the time with the Digital Crown.
            if index % 2 == 0 { anything("Leave theater", in: app).tap() } else { XCUIDevice.shared.press(.home) }
            for _ in 0..<6 where !card("Sunset", in: app).exists {
                if back(in: app).waitForExistence(timeout: 20) { back(in: app).tap() } else { app.otherElements["Video"].firstMatch.tap() }
                _ = card("Sunset", in: app).waitForExistence(timeout: 10)
            }
        }
    }
}
