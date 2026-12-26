// Temporary, added to TourTests.swift. What becomes of a 180° or 360° video in the system's own player, which shows it all around by
// itself? What does ReVision make of that, and can its theater still take over? The app's log says the rest.
extension TourTests {
    @MainActor private func tell(_ what: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init("revision.\(what)" as CFString), nil, nil, true)
    }

    @MainActor private func look(_ name: String, after seconds: Double, in app: XCUIApplication) {
        picture("around-\(name)", after: seconds, describing: app)
        let names = ["Leave theater", "Viewing", "Watch in the theater", "ReVision Theater", "Surroundings"].filter { anything($0, in: app).exists }
        print("AROUND \(name): back \(back(in: app).exists), play button \(playButton(in: app).exists ? playButton(in: app).label : "none"), \(names), app \(app.state.rawValue)")
    }

    @MainActor private func goBack(in app: XCUIApplication) {
        tell("pause")
        for _ in 0..<4 where !card("Sunset", in: app).exists {
            Thread.sleep(forTimeInterval: 3)
            if back(in: app).exists { back(in: app).tap() } else { print("AROUND no Back button") }
            _ = card("Sunset", in: app).waitForExistence(timeout: 15)
        }
        print("AROUND library is there: \(card("Sunset", in: app).exists)")
    }

    /// Opened with a tap.
    @MainActor func test7AroundFromTheLibrary() {
        let app = launch()
        continueAfterFailure = true
        XCTAssert(card("Alone", in: app).waitForExistence(timeout: 300))
        card("Alone", in: app).tap()
        look("a1-playing", after: 20, in: app)
        tell("pause")
        look("a2-paused", after: 5, in: app)
        let viewing = app.buttons["Viewing"].firstMatch
        if viewing.exists {
            viewing.tap()
            look("a3-viewing", after: 4, in: app)
        }
        let watch = app.buttons["Watch in the theater"].firstMatch
        if watch.exists { watch.tap() } else { tell("theater") }
        look("a4-theater", after: 20, in: app)
        if anything("Leave theater", in: app).exists {
            anything("Leave theater", in: app).tap()
            look("a5-left", after: 20, in: app)
        }
        XCUIDevice.shared.press(.home)
        look("a6-crown", after: 12, in: app)
        goBack(in: app)
        look("a7-library", after: 5, in: app)
    }

    /// With surroundings, which are an immersive space too.
    @MainActor func test7AroundWithSurroundings() {
        let app = launch()
        continueAfterFailure = true
        XCTAssert(anything("Surroundings", in: app).waitForExistence(timeout: 300))
        choose("Stars", in: app)
        look("b1-stars", after: 7, in: app)
        card("Alone", in: app).tap()
        look("b2-playing", after: 20, in: app)
        tell("pause")
        look("b3-paused", after: 5, in: app)
        goBack(in: app)
        look("b4-library", after: 8, in: app)
        if anything("Surroundings", in: app).exists { choose("Off", in: app) }
        look("b5-off", after: 6, in: app)
    }

    /// From the theater back to the window.
    @MainActor func test7AroundAfterTheTheater() {
        let app = launch()
        _ = enterTheater(with: "Alone", in: app)
        continueAfterFailure = true
        look("c1-theater", after: 10, in: app)
        anything("Leave theater", in: app).tap()
        look("c2-left", after: 20, in: app)
        tell("theater")
        look("c3-theater-again", after: 20, in: app)
        XCUIDevice.shared.press(.home)
        look("c4-crown", after: 15, in: app)
        XCUIDevice.shared.press(.home)
        look("c5-crown-again", after: 12, in: app)
        if app.state != .runningForeground { app.activate() }
        goBack(in: app)
        look("c6-library", after: 5, in: app)
        _ = enterTheater(with: "Sunset", in: app)
        look("c7-sunset", after: 12, in: app)
    }
}
