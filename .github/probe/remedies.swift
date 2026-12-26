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
            if endsWithCrown {
                XCUIDevice.shared.press(.home)
            } else {
                // A paused video's controls stay, and so the Back button works.
                app.buttons["Pause"].firstMatch.tap()
                XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
                anything("Leave theater", in: app).tap()
            }
            XCTAssert(playButton(in: app).wait(for: \.label, toEqual: "Play", timeout: 120))
            open(back(in: app), toShow: card("Sunset", in: app))
        }
        guard way == "asis" else { return }
        // And while a video plays? The player hides its controls after five seconds, until someone taps the picture.
        card("Sunset", in: app).tap()
        let video = app.otherElements["Video"].firstMatch
        XCTAssert(video.waitForExistence(timeout: 120))
        Thread.sleep(forTimeInterval: 12)
        for attempt in 1...6 where !card("Sunset", in: app).exists {
            video.tap()
            back(in: app).tap()
            let hasWorked = card("Sunset", in: app).waitForExistence(timeout: 20)
            print("BACK while playing, attempt \(attempt): \(hasWorked ? "worked" : "didn't work")")
        }
        picture("\(way)-back-while-playing")
    }
}
