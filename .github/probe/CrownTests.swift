// Temporary. Presses the Digital Crown while ProbeApp.swift is in the theater, and comes back.
import XCTest

final class CrownTests: XCTestCase {
    @MainActor func testDefault() { crown("default") }
    @MainActor func testAbove() { crown("above") }

    @MainActor
    private func crown(_ way: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["crown", way]
        app.launch()
        let leave = app.descendants(matching: .any)["Leave theater"].firstMatch
        XCTAssert(leave.waitForExistence(timeout: 240))
        picture("90-\(way)-theater", after: 8)
        XCUIDevice.shared.press(.home)
        picture("91-\(way)-home", after: 8)
        app.activate()
        picture("92-\(way)-back", after: 10, describing: app)
        picture("93-\(way)-later", after: 15)
        XCUIDevice.shared.press(.home)
        picture("94-\(way)-home-again", after: 5)
        app.activate()
        picture("95-\(way)-back-again", after: 8)
    }

    @MainActor
    private func picture(_ name: String, after seconds: Double, describing app: XCUIApplication? = nil) {
        Thread.sleep(forTimeInterval: seconds)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/\(name)")!)
        request.httpMethod = "POST"
        request.httpBody = app.map { Data($0.debugDescription.utf8) }
        let answered = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { _, _, _ in answered.signal() }.resume()
        answered.wait()
    }
}
