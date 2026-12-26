
// Temporary, added to TourTests.swift. What becomes of the theater when one of Apple's environments is around?
extension TourTests {
    @MainActor func test7Automatic() { watchInAnEnvironment("automatic") }
    @MainActor func test8Coexist() { watchInAnEnvironment("coexist") }

    @MainActor
    private func watchInAnEnvironment(_ way: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [way]
        app.launch()
        let deadline = Date.now + Self.patience
        while (try? app.snapshot()) == nil, Date.now < deadline { Thread.sleep(forTimeInterval: 1) }

        // Pause, so that the player's controls stay.
        _ = enterTheater(with: "Sunset", in: app)
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: Self.patience))
        leaveTheater(in: app, picture: "\(way)-0-paused")

        // Into Apple's environment, and from there to ReVision's theater.
        let picker = app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch
        let light = anything("UIA.LinearMediaKit.EnvironmentPicker.simulator-day", in: app)
        picker.tap()
        XCTAssert(light.waitForExistence(timeout: 60))
        light.tap()
        picture("\(way)-1-environment", after: 12, describing: app)
        let theater = anything("ReVision Theater", in: app)
        for _ in 0..<4 where !theater.exists {
            if picker.exists { picker.tap() } else { app.otherElements["Video"].firstMatch.tap() }
            _ = theater.waitForExistence(timeout: 20)
        }
        picture("\(way)-2-menu", after: 1, describing: app)
        theater.tap()
        let leave = anything("Leave theater", in: app)
        look("\(way)-3-theater", at: leave)

        if leave.exists {
            leave.tap()
            picture("\(way)-4-window", after: 12, describing: app)
        }
        // And from the library.
        if back(in: app).waitForExistence(timeout: 60) { back(in: app).tap() }
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        picture("\(way)-5-library", after: 8, describing: app)
        card("Sunset", in: app).press(forDuration: 1.5)
        let watch = app.buttons["Watch in the theater"].firstMatch
        XCTAssert(watch.waitForExistence(timeout: 30))
        watch.tap()
        look("\(way)-6-theater", at: leave)

        // Other surroundings, and back.
        guard leave.exists else { return }
        anything("Viewing options", in: app).tap()
        for surroundings in ["Stars", "Room"] {
            app.buttons[surroundings].firstMatch.tap()
            picture("\(way)-7-\(surroundings)", after: 8)
        }
        XCUIDevice.shared.press(.home)
        picture("\(way)-8-digital-crown", after: 12, describing: app)

        // A video that's all around, after an ordinary one.
        if back(in: app).waitForExistence(timeout: 60) { back(in: app).tap() }
        XCTAssert(card("Swimming", in: app).waitForExistence(timeout: Self.patience))
        card("Swimming", in: app).press(forDuration: 1.5)
        XCTAssert(watch.waitForExistence(timeout: 30))
        watch.tap()
        look("\(way)-9-180", at: leave)
    }

    @MainActor
    private func look(_ name: String, at leave: XCUIElement) {
        for second in [2, 5, 15] {
            picture("\(name)-\(second)", after: second == 2 ? 2 : second == 5 ? 3 : 10)
            print("ENVIRONMENT \(name) after about \(second) s: the remote is \(leave.exists ? "there" : "not there")")
        }
    }
}
