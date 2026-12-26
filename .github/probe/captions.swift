// Temporary, added to TourTests.swift. What the system player's own menu does to the captions.
extension TourTests {
    @MainActor func test7CaptionsMenu() {
        let app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
        leaveTheater(in: app, picture: "menu-0")
        app.descendants(matching: .any)["UIA.LinearMediaKit.MoreMenu.more-menu-selection"].firstMatch.tap()
        picture("menu-1", after: 4, describing: app)
        func tapFirst(_ names: [String], picture name: String) {
            for text in names {
                let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
                if entry.waitForExistence(timeout: 5) {
                    print("MENU taps \(text): \(entry.label)")
                    entry.tap()
                    picture(name, after: 4, describing: app)
                    return
                }
            }
            print("MENU has none of \(names)")
        }
        tapFirst(["Subtitles", "Captions"], picture: "menu-2")
        tapFirst(["English", "Unknown language", "On"], picture: "menu-3")
        let theater = anything("ReVision Theater", in: app)
        open(app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch, toShow: theater)
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: 60))
        picture("menu-4-theater", after: 5)
        leaveTheater(in: app, picture: "menu-5-window")
        picture("menu-6-window", after: 5)
    }
}
