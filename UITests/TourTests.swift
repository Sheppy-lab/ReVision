import XCTest

/// Uses the app the way its owner does, from pairing to the theater, with the stand-in companion.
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

        // Save a video from a copied link.
        app.buttons["Library"].firstMatch.tap()
        UIPasteboard.general.string = "Look at this! https://youtu.be/ordinaryvid"
        app.buttons["Paste"].firstMatch.tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Channel'")).firstMatch
        XCTAssert(card.waitForExistence(timeout: 60))
        await picture("3-library")

        // Watch it in the window, then in the theater.
        card.tap()
        let theater = app.buttons["Theater"]
        XCTAssert(theater.waitForExistence(timeout: 15))
        await picture("4-player")
        theater.tap()
        let options = app.buttons["Viewing options"].firstMatch
        XCTAssert(options.waitForExistence(timeout: 30))
        await picture("5-theater")

        options.tap()
        for (index, seat) in ["Cinema", "Front row", "Lying down", "Plane seat"].enumerated() {
            app.buttons[seat].firstMatch.tap()
            await picture("6-\(index + 1)-\(seat)")
        }
        app.buttons["Front row"].firstMatch.tap()
        for (index, surroundings) in ["Void", "Stars", "Dusk"].enumerated() {
            app.buttons[surroundings].firstMatch.tap()
            await picture("7-\(index + 1)-\(surroundings)")
        }

        app.buttons["Leave theater"].firstMatch.tap()
        XCTAssert(theater.waitForExistence(timeout: 30))
        await picture("8-back")
    }

    /// Gives things a moment to settle, then asks the Mac for a screenshot.
    private func picture(_ name: String) async {
        try? await Task.sleep(for: .seconds(3))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        _ = try? await URLSession.shared.data(for: request)
    }
}
