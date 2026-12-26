// Temporary, added to TourTests.swift. Does the player's Back button lead to the library while a video plays, and after the theater?
extension TourTests {
    private static let variant = ProcessInfo.processInfo.environment["VARIANT"] ?? ""

    @MainActor func test7Back() {
        var app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: 300))
        card("Sunset", in: app).tap()
        goBack(from: "1-library", in: app)

        app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        Thread.sleep(forTimeInterval: 6)
        anything("Leave theater", in: app).tap()
        goBack(from: "2-theater", in: app)

        app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
        anything("Leave theater", in: app).tap()
        goBack(from: "3-paused", in: app)
    }

    @MainActor private func goBack(from place: String, in app: XCUIApplication) {
        XCTAssert(app.otherElements["Video"].firstMatch.waitForExistence(timeout: 120))
        Thread.sleep(forTimeInterval: 8)
        picture("\(Self.variant)-\(place)-0", describing: app)
        for attempt in 1...6 {
            let button = back(in: app)
            let isThere = button.exists
            print("BACK \(Self.variant) \(place) \(attempt): the button is \(isThere ? "there" : "missing"), hittable \(isThere && button.isHittable), and the other one says \(playButton(in: app).exists ? playButton(in: app).label : "nothing")")
            if isThere { button.tap() } else { app.otherElements["Video"].firstMatch.tap() }
            if card("Sunset", in: app).waitForExistence(timeout: 6) {
                print("BACK \(Self.variant) \(place) worked at attempt \(attempt)")
                return
            }
            picture("\(Self.variant)-\(place)-\(attempt)", after: 0.5)
        }
        print("BACK \(Self.variant) \(place) NEVER worked")
        picture("\(Self.variant)-\(place)-end", describing: app)
    }
}
