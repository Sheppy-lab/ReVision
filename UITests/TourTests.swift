import XCTest

/// Uses the app the way its owner does, with the stand-in companion and the videos that
/// `companion/tests/demo_videos.py` draws. The tests run in order, each picking up where the last one left off.
///
/// If `.github/screenshots.py` is running on the Mac, it takes a picture at each stop.
final class TourTests: XCTestCase {
    private static let titles = ["Sunset from the pier", "Seven hours of aurora", "Swimming through a reef", "Alone in the desert"]
    /// Simulators on borrowed Macs can be very slow, and how fast this goes isn't what's being tested.
    private static let patience: TimeInterval = 180

    @MainActor
    func test1PairAndSave() async throws {
        let app = launch()
        XCTAssert(app.staticTexts["Nothing saved yet"].waitForExistence(timeout: Self.patience))
        await picture("1-empty")

        // Pair. The Mac turns up by itself, and when a network hides it, its address can be typed.
        app.buttons["Settings"].firstMatch.tap()
        let forget = app.buttons["Forget this Mac"]
        if forget.waitForExistence(timeout: 5) { forget.tap() }
        let code = app.textFields["Code shown on your Mac"]
        XCTAssert(code.waitForExistence(timeout: Self.patience))
        let address = app.textFields["Or type its address, such as my-mac.local"]
        if !address.waitForNonExistence(timeout: 30) {
            address.tap()
            address.typeText("127.0.0.1")
        }
        code.tap()
        code.typeText("123456")
        await picture("2-1-pairing", describing: app)
        app.buttons["Pair"].tap()
        XCTAssert(forget.waitForExistence(timeout: Self.patience))
        await picture("2-2-settings")

        // Save four videos from copied links.
        app.buttons["Library"].firstMatch.tap()
        UIPasteboard.general.strings = ["sunsetdemo1", "auroraedemo", "reefdemo180", "desertde360"].map { "Look at this! https://youtu.be/\($0)" }
        app.buttons["Paste"].firstMatch.tap()
        await picture("3-saving", after: 1)
        for title in Self.titles { XCTAssert(card(title, in: app).waitForExistence(timeout: Self.patience), title) }
        await picture("4-library", describing: app)
    }

    @MainActor
    func test2WatchInTheWindow() async throws {
        let app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        card("Sunset", in: app).tap()
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience))
        await picture("5-1-player", describing: app)

        // ReVision's own tab sits under the player's controls.
        let viewing = app.buttons["Viewing"].firstMatch
        let watch = app.buttons["Watch in the theater"].firstMatch
        for _ in 0..<3 where !watch.exists {
            if showControls(until: viewing, in: app) { viewing.tap() }
            _ = watch.waitForExistence(timeout: 10)
        }
        await picture("5-2-viewing", describing: app)
        continueAfterFailure = true  // whatever's wrong with the tab, the rest is worth a look too
        XCTAssert(watch.exists, "The Viewing tab should open")
        continueAfterFailure = false

        // The theater is among the player's environments, and leaving it leads back to the same video.
        let environments = app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch
        XCTAssert(showControls(until: environments, in: app))
        environments.tap()
        let theater = anything("ReVision Theater", in: app)
        XCTAssert(theater.waitForExistence(timeout: 30))
        await picture("5-3-environments", describing: app)
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: Self.patience))
        await picture("5-4-theater")
        anything("Leave theater", in: app).tap()
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience))
        await picture("5-5-window", describing: app)

        XCTAssert(showControls(until: back(in: app), in: app))
        back(in: app).tap()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience), "Back should lead to the library")
        await picture("5-6-library")
    }

    @MainActor
    func test3WatchInTheTheater() async throws {
        let app = launch()
        let options = enterTheater(with: "Sunset", in: app)
        await picture("6-theater", describing: app)
        options.tap()
        for (index, seat) in ["Cinema", "Front row", "Lying down", "Plane seat"].enumerated() {
            app.buttons[seat].firstMatch.tap()
            await picture("7-\(index + 1)-\(seat)")
        }
        app.buttons["Front row"].firstMatch.tap()
        for (index, surroundings) in ["Void", "Stars", "Dusk"].enumerated() {
            app.buttons[surroundings].firstMatch.tap()
            await picture("8-\(index + 1)-\(surroundings)")
        }

        // Leaving brings the window back, still playing the same video.
        app.buttons["Leave theater"].firstMatch.tap()
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience))
        await picture("9-back", describing: app)
    }

    @MainActor
    func test4WatchAllAround() async throws {
        for (name, title) in [("180", "Swimming"), ("360", "Alone")] {
            let app = launch()
            _ = enterTheater(with: title, in: app)
            await picture(name, after: 6)
        }
    }

    // MARK: Getting around

    @MainActor
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        return app
    }

    /// A video's card in the library.
    @MainActor
    private func card(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// Anything that goes by a name. A button that opens a menu or stays pressed isn't a button to the system.
    @MainActor
    private func anything(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[name].firstMatch
    }

    /// The way out of the system's player.
    @MainActor
    private func back(in app: XCUIApplication) -> XCUIElement {
        app.buttons["UIA.LinearMediaKit.PlaybackControls.close"].firstMatch
    }

    /// The player's controls fade away by themselves. Tapping the picture brings them back.
    @MainActor
    private func showControls(until button: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<4 {
            if button.waitForExistence(timeout: 5), button.isHittable { return true }
            app.windows.firstMatch.tap()
        }
        return button.exists && button.isHittable
    }

    /// Goes straight to the big screen from the library, and returns the button for the remote's options.
    @MainActor
    private func enterTheater(with title: String, in app: XCUIApplication) -> XCUIElement {
        XCTAssert(card(title, in: app).waitForExistence(timeout: Self.patience), title)
        card(title, in: app).press(forDuration: 1.5)
        let watch = app.buttons["Watch in the theater"].firstMatch
        XCTAssert(watch.waitForExistence(timeout: 30))
        watch.tap()
        let options = anything("Viewing options", in: app)
        XCTAssert(options.waitForExistence(timeout: Self.patience))
        return options
    }

    /// Gives things a moment to settle, then asks the Mac for a screenshot.
    @MainActor
    private func picture(_ name: String, after seconds: Double = 3, describing app: XCUIApplication? = nil) async {
        try? await Task.sleep(for: .seconds(seconds))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        request.httpBody = app.map { Data($0.debugDescription.utf8) }
        _ = try? await URLSession.shared.data(for: request)
    }

    @MainActor
    override func tearDown() async throws {
        if testRun?.hasSucceeded == false { await picture("failed-\(name.filter(\.isLetter))", describing: XCUIApplication()) }
    }
}
