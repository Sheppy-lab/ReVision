// Temporary, added to TourTests.swift. Turns captions on and off with the system player's own menu, and with the remote.
extension TourTests {
    /// The simulator is muted, and then the system shows captions by itself. Headsets mostly aren't.
    @MainActor func test6TurnUpTheSound() {
        let app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
        leaveTheater(in: app, picture: "sound-0")
        let volume = app.sliders["Volume"].firstMatch
        XCTAssert(volume.waitForExistence(timeout: 60))
        print("MENU volume \(volume.value ?? "unknown")")
        volume.adjust(toNormalizedSliderPosition: 0.6)
        print("MENU volume \(volume.value ?? "unknown") after moving the slider")
        picture("sound-1", after: 3)
        if volume.value as? String == "0%" {
            volume.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
            print("MENU volume \(volume.value ?? "unknown") after tapping the slider")
        }
        if volume.value as? String == "0%" {
            app.images["speaker.slash.fill"].firstMatch.tap()
            print("MENU volume \(volume.value ?? "unknown") after tapping the loudspeaker")
        }
        picture("sound-2", after: 3)
    }

    @MainActor func test7CaptionsMenu() {
        let app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        let captions = anything("Captions", in: app)
        XCTAssert(captions.wait(for: \.isEnabled, toEqual: true, timeout: 120))
        print("MENU 0 captions are \(captions.value ?? "nothing") at first")
        if captions.value as? String == "1" { captions.tap() }
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
        leaveTheater(in: app, picture: "menu-0")

        // visionOS 26.5 says "On (Language)" while it shows them because the video is in a foreign language.
        choose(["On", "English", "On (Language)"], step: "1", in: app)
        visitTheater(expecting: true, step: "2", in: app)
        choose(["Off"], step: "3", in: app)
        visitTheater(expecting: false, step: "4", in: app)
        // The other way round: the remote turns them on, and the menu should know.
        let theater = anything("ReVision Theater", in: app)
        open(app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch, toShow: theater)
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: 60))
        anything("Captions", in: app).tap()
        picture("menu-5-theater-on", after: 4)
        leaveTheater(in: app, picture: "menu-6-window-on")
        // What's turned off here stays off for the next video, whatever new players do to the setting.
        choose(["Off"], step: "7", in: app)
        open(back(in: app), toShow: card("Sunset", in: app))
        card("Sunset", in: app).tap()
        XCTAssert(back(in: app).waitForExistence(timeout: 120))
        picture("menu-8-next-video", after: 8)
    }

    /// Opens the menu, tells what's selected in it, and picks one of these.
    @MainActor private func choose(_ names: [String], step: String, in app: XCUIApplication) {
        let more = app.descendants(matching: .any)["UIA.LinearMediaKit.MoreMenu.more-menu-selection"].firstMatch
        if !more.waitForExistence(timeout: 30) { picture("menu-\(step)-missing", describing: app) }
        more.tap()
        let subtitles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Subtitles' OR label BEGINSWITH 'Captions'")).firstMatch
        XCTAssert(subtitles.waitForExistence(timeout: 60))
        subtitles.tap()
        picture("menu-\(step)-before", after: 4, describing: app)
        for button in app.buttons.allElementsBoundByIndex where button.isSelected { print("MENU \(step) selected: \(button.label)") }
        for name in names {
            let entry = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
            guard entry.exists else { continue }
            print("MENU \(step) taps \(name)")
            entry.tap()
            picture("menu-\(step)-after", after: 6)
            return
        }
        print("MENU \(step) has none of \(names)")
    }

    @MainActor private func visitTheater(expecting isOn: Bool, step: String, in app: XCUIApplication) {
        let theater = anything("ReVision Theater", in: app)
        for _ in 0..<3 where !theater.exists {
            app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch.tap()
            _ = theater.waitForExistence(timeout: 30)
        }
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 3)
        print("MENU \(step) in the theater, captions should be \(isOn), and the remote says \(anything("Captions", in: app).value ?? "nothing")")
        picture("menu-\(step)-theater", after: 3)
        leaveTheater(in: app, picture: "menu-\(step)-window")
    }
}
