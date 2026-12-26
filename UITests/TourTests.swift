import XCTest

/// Uses the app the way its owner does, from pairing to the theater, with the stand-in companion and the
/// videos `companion/tests/demo_videos.py` draws.
///
/// If `.github/screenshots.py` is running on the Mac, it takes a picture at each stop.
final class TourTests: XCTestCase {
    @MainActor
    func testTour() async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssert(app.staticTexts["Nothing saved yet"].waitForExistence(timeout: 60))
        await picture("1-empty")

        // Pair by typing the address, as someone would whose network hides the Mac.
        app.buttons["Settings"].firstMatch.tap()
        let forget = app.buttons["Forget this Mac"]
        if forget.waitForExistence(timeout: 5) { forget.tap() }
        let address = app.textFields["Or type its address, such as my-mac.local"]
        XCTAssert(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText("127.0.0.1")
        let code = app.textFields["Code shown on your Mac"]
        code.tap()
        code.typeText("123456")
        app.buttons["Pair"].tap()
        XCTAssert(app.staticTexts["Test Mac"].waitForExistence(timeout: 15))
        await picture("2-settings")

        // Save four videos from copied links.
        app.buttons["Library"].firstMatch.tap()
        UIPasteboard.general.strings = ["sunsetdemo1", "auroraedemo", "reefdemo180", "desertde360"].map { "Look at this! https://youtu.be/\($0)" }
        app.buttons["Paste"].firstMatch.tap()
        await picture("3-saving", after: 1)
        let titles = ["Sunset from the pier", "Seven hours of aurora", "Swimming through a reef", "Alone in the desert"]
        for title in titles { XCTAssert(video(title, in: app).waitForExistence(timeout: 90), title) }
        await picture("4-library")

        // Watch one in the window, then in the theater.
        video("Sunset", in: app).tap()
        let theater = app.buttons["Theater"]
        XCTAssert(theater.waitForExistence(timeout: 15))
        await picture("5-player")
        theater.tap()
        let options = app.buttons["Viewing options"].firstMatch
        XCTAssert(options.waitForExistence(timeout: 30))
        await picture("6-theater")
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

        // Leaving brings the window back where it was.
        leave(app)
        XCTAssert(theater.waitForExistence(timeout: 30))
        await picture("9-back")

        for (name, title) in [("180", "Swimming"), ("360", "Alone")] {
            app.buttons["Library"].firstMatch.tap()
            XCTAssert(video(title, in: app).waitForExistence(timeout: 15))
            video(title, in: app).tap()
            XCTAssert(theater.waitForExistence(timeout: 15))
            theater.tap()
            XCTAssert(options.waitForExistence(timeout: 30))
            await picture(name, after: 5)
            leave(app)
            XCTAssert(theater.waitForExistence(timeout: 30))
        }
    }

    /// A video's card in the library.
    @MainActor
    private func video(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    @MainActor
    private func leave(_ app: XCUIApplication) {
        app.buttons["Leave theater"].firstMatch.tap()
    }

    /// Gives things a moment to settle, then asks the Mac for a screenshot.
    private func picture(_ name: String, after seconds: Double = 3) async {
        try? await Task.sleep(for: .seconds(seconds))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        _ = try? await URLSession.shared.data(for: request)
    }
}
