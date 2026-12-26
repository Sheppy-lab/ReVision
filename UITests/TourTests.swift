import XCTest

/// Uses the app the way its owner does, with the stand-in companion and the videos that
/// `companion/tests/demo_videos.py` draws. The tests run in order, each picking up where the last one left off.
///
/// If `.github/screenshots.py` is running on the Mac, it takes pictures at each stop, and the tests check that what
/// should be on them is there. With `TEST_RUNNER_EXPECTS_PICTURES=1` for xcodebuild they fail without it.
///
/// They aren't `async`, because XCTest can't stop such a test at its first failure.
final class TourTests: XCTestCase {
    private static let titles = ["Sunset from the pier", "Seven hours of aurora", "Swimming through a reef", "Alone in the desert"]
    /// Simulators on borrowed Macs can be very slow, and how fast this goes isn't what's being tested.
    private static let patience: TimeInterval = 300
    /// How bright a dimmed room can be, next to how it was before.
    private static let dimmed = 0.1...0.7

    @MainActor
    func test1PairAndSave() {
        let app = launch()
        XCTAssert(app.staticTexts["Nothing saved yet"].waitForExistence(timeout: Self.patience))
        picture("1-empty")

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
        picture("2-1-pairing")
        app.buttons["Pair"].tap()
        XCTAssert(forget.waitForExistence(timeout: Self.patience))
        picture("2-2-settings")

        // Save four videos from copied links.
        app.buttons["Library"].firstMatch.tap()
        UIPasteboard.general.strings = ["sunsetdemo1", "auroraedemo", "reefdemo180", "desertde360"].map { "Look at this! https://youtu.be/\($0)" }
        app.buttons["Paste"].firstMatch.tap()
        picture("3-saving", after: 1)
        // The system copies them in the background, and on a busy Mac that has to wait until nothing else wants to run.
        let deadline = Date.now + Self.patience * 5
        for title in Self.titles { XCTAssert(card(title, in: app).waitForExistence(timeout: max(1, deadline.timeIntervalSinceNow)), title) }
        picture("4-library")
    }

    @MainActor
    func test2WatchInTheWindow() {
        var app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        card("Sunset", in: app).tap()
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience))
        see("5-1-player", "The window should show the video") { $0.showsSunsetInPlayer }

        // While a video plays, the system's player hides its controls, and a test can't tell. Once it's paused they stay, and
        // the theater's remote is always there for that.
        app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        turnCaptions(on: true, in: app)
        app.buttons["Pause"].firstMatch.tap()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: Self.patience))
        leaveTheater(in: app, picture: "5-2-paused")
        expectPause(in: app)

        // The theater is among the player's environments, and leaving it leads back to the same video.
        let theater = anything("ReVision Theater", in: app)
        open(app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch, toShow: theater)
        picture("5-3-environments")
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: Self.patience))
        see("5-4-theater", "The screen should show the video") { $0.showsSunset }
        expectCaptions(on: true, in: app)
        turnCaptions(on: false, in: app)
        leaveTheater(in: app, picture: "5-5-window")

        // ReVision's own tab, under the player's controls, leads there too. The second visit has to go like the first,
        // although the window that closed for that one lives on behind the scenes.
        let watch = app.buttons["Watch in the theater"].firstMatch
        open(app.buttons["Viewing"].firstMatch, toShow: watch)
        picture("5-6-viewing")
        watch.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: Self.patience))
        XCTAssert(back(in: app).waitForNonExistence(timeout: Self.patience), "Only the remote should be open")
        see("5-7-theater-again", "The screen should show the video again") { $0.showsSunset }
        expectCaptions(on: false, in: app)
        leaveTheater(in: app, picture: "5-8-window-again")

        open(back(in: app), toShow: card("Sunset", in: app))
        picture("5-9-library")
    }

    @MainActor
    func test3WatchInTheTheater() {
        let app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        let room = picture("6-1-room")?.wall ?? 0
        let options = enterTheater(with: "Sunset", in: app)
        see("6-2-theater", "The screen should show the video, in a dimmed room") { $0.showsSunset && Self.dimmed.contains($0.wall / room) }

        options.tap()
        for (index, seat) in ["Front row", "Cinema", "Lying down", "Plane seat"].enumerated() {
            app.buttons[seat].firstMatch.tap()
            // Someone lying down has it above them, where this picture doesn't reach.
            see("7-\(index + 1)-\(seat)", "\(seat) should show the video") { $0.showsSunset || seat == "Lying down" }
        }
        XCTAssertGreaterThan(app.staticTexts["Sunset from the pier"].firstMatch.frame.minY, 20, "The remote should have grown with its options")
        // The last seat has the smallest screen, and so the most to see around it.
        for (index, (surroundings, light)) in [("Void", 0...0.1), ("Stars", 0...0.1), ("Dusk", 0.1...0.4)].enumerated() {
            app.buttons[surroundings].firstMatch.tap()
            see("8-\(index + 1)-\(surroundings)", "\(surroundings) should show the video, and take the room's place") {
                $0.showsSunset && light.contains($0.wall / room)
            }
        }

        // Leaving brings the window back, still playing the same video.
        leaveTheater(in: app, picture: "8-4-window")

        // By now the player has hidden its controls. A tap on the picture brings them back for five seconds, and that can be
        // too short for a test on a busy Mac.
        for _ in 0..<10 where !card("Sunset", in: app).exists {
            app.otherElements["Video"].firstMatch.tap()
            back(in: app).tap()
            _ = card("Sunset", in: app).waitForExistence(timeout: 15)
        }
        XCTAssert(card("Sunset", in: app).exists, "The player's Back button should lead to the library")
    }

    /// A video that's all around takes the room's place, and the next ordinary one has to bring it back.
    @MainActor
    func test4WatchAllAround() {
        let app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        let room = picture("9-1-room")?.wall ?? 0
        _ = enterTheater(with: "Swimming", in: app)
        see("9-2-180", "The reef should be all around") { $0.showsReef }
        pressDigitalCrown(in: app)
        open(back(in: app), toShow: card("Sunset", in: app))
        _ = enterTheater(with: "Sunset", in: app)
        see("9-3-room-again", "The room should be back, only dimmed") { $0.showsSunset && Self.dimmed.contains($0.wall / room) }
        pressDigitalCrown(in: app)
        open(back(in: app), toShow: card("Sunset", in: app))
        _ = enterTheater(with: "Alone", in: app)
        see("9-4-360", "The desert should be all around") { $0.showsDesert }
    }

    @MainActor
    func test5PressTheDigitalCrown() {
        let app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        pressDigitalCrown(in: app)
        expectPause(in: app)
        see("10-window", "The window should be where the viewer is looking") { $0.showsSunsetInPlayer }
    }

    /// The library can have other surroundings too. Their space has to open in a style that fits, and to change it when they do.
    @MainActor
    func test6ChangeTheSurroundings() {
        let app = launch()
        XCTAssert(anything("Surroundings", in: app).waitForExistence(timeout: Self.patience))
        let room = picture("11-1-room")?.wall ?? 0
        let light = ["Off": 0.9...1.1, "Dimmed room": Self.dimmed, "Stars": 0...0.1]
        for (index, choice) in ["Dimmed room", "Off", "Stars", "Off", "Dimmed room", "Stars", "Dimmed room", "Off"].enumerated() {
            choose(choice, in: app)
            see("11-\(index + 2)-\(choice)", "\(choice): that's not what's around the library") { light[choice]!.contains($0.wall / room) }
        }
    }

    // MARK: Getting around

    @MainActor
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        // On a busy Mac it can take minutes until the app answers, and a test that looks for something before then fails.
        let deadline = Date.now + Self.patience
        while (try? app.snapshot()) == nil, Date.now < deadline { Thread.sleep(forTimeInterval: 1) }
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

    /// Picks what's around the library.
    @MainActor
    private func choose(_ surroundings: String, in app: XCUIApplication) {
        anything("Surroundings", in: app).tap()
        let choice = app.buttons[surroundings].firstMatch
        XCTAssert(choice.waitForExistence(timeout: Self.patience), surroundings)
        choice.tap()
    }

    /// The way out of the system's player.
    @MainActor
    private func back(in app: XCUIApplication) -> XCUIElement {
        app.buttons["UIA.LinearMediaKit.PlaybackControls.close"].firstMatch
    }

    /// The system player's button for playing and pausing. It's labelled with what it would do.
    @MainActor
    private func playButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons["UIA.LinearMediaKit.PlaybackControls.toggle-playback"].firstMatch
    }

    /// Makes sure that the video has paused in the system's player. One that has ended would say "Play" as well.
    @MainActor
    private func expectPause(in app: XCUIApplication) {
        XCTAssert(playButton(in: app).wait(for: \.label, toEqual: "Play", timeout: Self.patience), "The video should have paused")
        XCTAssertFalse(app.staticTexts["RemainingTime"].firstMatch.label.hasSuffix("−0:00"), "The video ended instead of pausing")
    }

    /// Taps one of a paused player's controls until what it leads to is there.
    @MainActor
    private func open(_ control: XCUIElement, toShow content: XCUIElement) {
        for _ in 0..<4 {
            control.tap()
            if content.waitForExistence(timeout: 60) { return }
        }
        XCTFail("\(control) doesn't work")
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

    /// The remote's switch for captions, once the video has loaded and turns out to have some.
    @MainActor
    private func captionSwitch(in app: XCUIApplication) -> XCUIElement {
        let captions = anything("Captions", in: app)
        XCTAssert(captions.wait(for: \.isEnabled, toEqual: true, timeout: Self.patience), "The video should have captions")
        return captions
    }

    /// Turns captions on or off with the remote. Until then the headset's own setting counts, and "automatic" can mean either.
    @MainActor
    private func turnCaptions(on isOn: Bool, in app: XCUIApplication) {
        let (captions, wanted) = (captionSwitch(in: app), isOn ? "1" : "0")
        guard captions.value as? String != wanted else { return }
        captions.tap()
        let deadline = Date.now + Self.patience
        while captions.value as? String != wanted, Date.now < deadline { Thread.sleep(forTimeInterval: 1) }
    }

    /// Makes sure that captions are as they were left.
    @MainActor
    private func expectCaptions(on isOn: Bool, in app: XCUIApplication) {
        XCTAssertEqual(captionSwitch(in: app).value as? String, isOn ? "1" : "0", "Nobody has turned captions \(isOn ? "off" : "on")")
    }

    /// Closes the theater without asking the app. Whoever comes back later needs a window.
    @MainActor
    private func pressDigitalCrown(in app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience), "The video should be waiting in the window")
        XCTAssert(anything("Leave theater", in: app).waitForNonExistence(timeout: Self.patience), "The remote should be gone")
    }

    /// Trades the theater for the window. While the video plays, the player's buttons may have faded, but not the video.
    @MainActor
    private func leaveTheater(in app: XCUIApplication, picture name: String) {
        let leave = anything("Leave theater", in: app)
        leave.tap()
        XCTAssert(app.otherElements["Video"].firstMatch.waitForExistence(timeout: Self.patience))
        XCTAssert(leave.waitForNonExistence(timeout: Self.patience))
        see(name, "The window should be back where the viewer is looking") { $0.showsSunsetInPlayer }
    }

    // MARK: Looking around

    /// Looks until everything is as it should be, twice in a row: once could be on the way to something else.
    @MainActor
    private func see(_ name: String, _ expectation: String, if isRight: (Sight) -> Bool) {
        let deadline = Date.now + Self.patience
        var times = 0
        while let sight = picture(name) {
            times = isRight(sight) ? times + 1 : 0
            if times == 2 { return }
            if Date.now > deadline { return XCTFail(expectation) }
        }
    }

    /// Gives things a moment to settle, then asks the Mac for a picture. Returns nil if it isn't taking any.
    @MainActor @discardableResult
    private func picture(_ name: String, after seconds: Double = 3, describing app: XCUIApplication? = nil) -> Sight? {
        Thread.sleep(forTimeInterval: seconds)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        request.timeoutInterval = Self.patience
        request.httpBody = app.map { Data($0.debugDescription.utf8) }
        let answered = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var answer: Data?
        URLSession.shared.dataTask(with: request) { data, _, _ in
            answer = data
            answered.signal()
        }.resume()
        answered.wait()
        let sight = answer.flatMap(Sight.init)
        if sight == nil, ProcessInfo.processInfo.environment["EXPECTS_PICTURES"] != nil { XCTFail("The Mac took no picture of \(name)") }
        return sight
    }

    @MainActor
    override func tearDown() async throws {
        if testRun?.failureCount != 0 { picture("failed-\(name.filter(\.isLetter))", describing: XCUIApplication()) }
    }
}

/// What the viewer sees, as 36 rows of 64 colours.
private struct Sight {
    private typealias Color = (red: Double, green: Double, blue: Double)
    private let bytes: [UInt8]

    init?(_ data: Data) {
        guard data.count == 64 * 36 * 3 else { return nil }
        bytes = [UInt8](data)
    }

    private func colors(columns: Range<Int>, rows: Range<Int>) -> [Color] {
        rows.flatMap { row in
            columns.map { column in
                let start = (row * 64 + column) * 3
                return (Double(bytes[start]), Double(bytes[start + 1]), Double(bytes[start + 2]))
            }
        }
    }

    private func average(columns: Range<Int>, rows: Range<Int>) -> Color {
        let all = colors(columns: columns, rows: rows)
        func average(_ channel: (Color) -> Double) -> Double { all.map(channel).reduce(0, +) / Double(all.count) }
        return (average { $0.red }, average { $0.green }, average { $0.blue })
    }

    /// Whether the demo's sunset is ahead, about as bright as it was drawn. Its glow by itself is paler.
    var showsSunset: Bool { showsSunset(horizon: 190, startingAbove: 26) }

    /// Whether it's ahead in the system's player, which takes some light away while its controls are up. A window that has
    /// come up in front of the remote sits too low.
    var showsSunsetInPlayer: Bool { showsSunset(horizon: 175, startingAbove: 15) }

    /// Looks for a deep blue sky that starts above this row, and below it for an orange horizon at least this bright.
    private func showsSunset(horizon: Double, startingAbove lowest: Int) -> Bool {
        func firstRow(where isRight: (Color) -> Bool) -> Int? { (2..<26).first { colors(columns: 20..<44, rows: $0..<$0 + 1).contains(where: isRight) } }
        guard let sky = firstRow(where: { $0.blue > 75 && $0.blue > $0.red * 1.25 }),
            let sun = firstRow(where: { $0.red > horizon && $0.red > $0.blue * 1.5 })
        else { return false }
        return sky < sun && sky < lowest
    }

    /// Whether the demo's reef is all around: bright blue water, out to the edge.
    var showsReef: Bool {
        let water = average(columns: 0..<10, rows: 4..<20)
        return water.blue > 130 && water.blue > water.red * 1.5
    }

    /// Whether the demo's desert is all around: bright sand, out to the edge.
    var showsDesert: Bool {
        let sand = average(columns: 0..<14, rows: 24..<34)
        return sand.red > 170 && sand.red > sand.blue * 1.7
    }

    /// How bright the corner of the room is, where neither windows nor the screen reach.
    var wall: Double {
        let corner = average(columns: 0..<4, rows: 0..<4)
        return corner.red + corner.green + corner.blue
    }
}
