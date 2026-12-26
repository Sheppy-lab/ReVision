import XCTest

/// Uses the app the way its owner does, with the stand-in companion and the videos that
/// `companion/tests/demo_videos.py` draws. The tests run in order, each picking up where the last one left off.
///
/// If `.github/screenshots.py` is running on the Mac, it takes a picture at each stop, and the tests check that what
/// should be on it is there. With `TEST_RUNNER_EXPECTS_PICTURES=1` for xcodebuild they fail without it.
///
/// They aren't `async`, because XCTest can't stop such a test at its first failure.
final class TourTests: XCTestCase {
    private static let titles = ["Sunset from the pier", "Seven hours of aurora", "Swimming through a reef", "Alone in the desert"]
    /// Simulators on borrowed Macs can be very slow, and how fast this goes isn't what's being tested.
    private static let patience: TimeInterval = 300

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
        picture("2-1-pairing", describing: app)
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
        picture("4-library", describing: app)
    }

    @MainActor
    func test2WatchInTheWindow() {
        let app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        card("Sunset", in: app).tap()
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience))
        pause(in: app)
        let window = picture("5-1-player", describing: app)
        XCTAssert(window?.showsSunsetInPlayer != false, "The window should show the video")

        // The theater is among the player's environments, and leaving it leads back to the same video.
        let theater = anything("ReVision Theater", in: app)
        open(app.switches["UIA.LinearMediaKit.PlaybackControls.environment-picker"].firstMatch, toShow: theater)
        picture("5-2-environments", describing: app)
        theater.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: Self.patience))
        XCTAssert(picture("5-3-theater")?.showsSunset != false, "The screen should show the video")
        leaveTheater(in: app, picture: "5-4-window")

        // ReVision's own tab, under the player's controls, leads there too. The second visit has to go like the first,
        // although the window that closed for that one lives on behind the scenes.
        let watch = app.buttons["Watch in the theater"].firstMatch
        open(app.buttons["Viewing"].firstMatch, toShow: watch)
        picture("5-5-viewing", describing: app)
        watch.tap()
        XCTAssert(anything("Leave theater", in: app).waitForExistence(timeout: Self.patience))
        XCTAssert(back(in: app).waitForNonExistence(timeout: Self.patience), "Only the remote should be open")
        XCTAssert(picture("5-6-theater-again")?.showsSunset != false, "The screen should show the video again")
        leaveTheater(in: app, picture: "5-7-window-again")

        open(back(in: app), toShow: card("Sunset", in: app))
        picture("5-8-library")
    }

    @MainActor
    func test3WatchInTheTheater() {
        let app = launch()
        XCTAssert(card("Sunset", in: app).waitForExistence(timeout: Self.patience))
        let room = picture("6-1-room")
        let options = enterTheater(with: "Sunset", in: app)
        let theater = picture("6-2-theater", describing: app)
        XCTAssert(theater?.showsSunset != false, "The screen should show the video")
        if let room, let theater { XCTAssertLessThan(theater.wall, room.wall * 0.7, "The room should be dimmed") }

        options.tap()
        for (index, seat) in ["Cinema", "Plane seat", "Lying down", "Front row"].enumerated() {
            app.buttons[seat].firstMatch.tap()
            let view = picture("7-\(index + 1)-\(seat)")
            // Someone lying down has it above them, where this picture doesn't reach.
            if seat != "Lying down" { XCTAssert(view?.showsSunset != false, "\(seat) should show the video") }
        }
        for (index, surroundings) in ["Void", "Stars", "Dusk"].enumerated() {
            app.buttons[surroundings].firstMatch.tap()
            let view = picture("8-\(index + 1)-\(surroundings)")
            XCTAssert(view?.showsSunset != false, "\(surroundings) should show the video")
        }

        // Leaving brings the window back, still playing the same video.
        leaveTheater(in: app, picture: "9-window")
    }

    @MainActor
    func test4WatchAllAround() {
        var app = launch()
        _ = enterTheater(with: "Swimming", in: app)
        XCTAssert(picture("180", after: 6)?.showsReef != false, "The reef should be all around")
        app = launch()
        _ = enterTheater(with: "Alone", in: app)
        XCTAssert(picture("360", after: 6)?.showsDesert != false, "The desert should be all around")
    }

    /// The Digital Crown closes the theater without asking the app, and whoever comes back later needs a window.
    @MainActor
    func test5PressTheDigitalCrown() {
        let app = launch()
        _ = enterTheater(with: "Sunset", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssert(back(in: app).waitForExistence(timeout: Self.patience), "The video should be waiting in the window")
        XCTAssert(anything("Leave theater", in: app).waitForNonExistence(timeout: Self.patience), "The remote should be gone")
        XCTAssert(playButton(in: app).wait(for: \.label, toEqual: "Play", timeout: 30), "The video should have paused")
        let window = picture("10-window", describing: app)
        XCTAssert(window?.showsSunsetInPlayer != false, "The window should be where the viewer is looking")
    }

    /// The library can have other surroundings too. Each time they open a space, in a style that has to fit.
    @MainActor
    func test6ChangeTheSurroundings() {
        let app = launch()
        XCTAssert(anything("Surroundings", in: app).waitForExistence(timeout: Self.patience))
        let room = picture("11-1-room")
        for (index, (choice, light)) in [("Dimmed room", 0.1...0.7), ("Stars", 0...0.1), ("Dimmed room", 0.1...0.7)].enumerated() {
            choose(choice, in: app)
            let view = picture("11-\(index + 2)-\(choice)", after: 6)
            if let room, let view { XCTAssert(light.contains(view.wall / room.wall), "\(choice) should be around the library") }
            choose("Off", in: app)
            let after = picture("11-\(index + 2)-off", after: 6)
            if let room, let after { XCTAssertGreaterThan(after.wall, room.wall * 0.9, "The room should be back") }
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

    /// Pauses the video, which keeps the player's controls on screen.
    @MainActor
    private func pause(in app: XCUIApplication) {
        let button = playButton(in: app)
        use(button) { button.wait(for: \.label, toEqual: "Play", timeout: 15) }
    }

    /// Taps one of the player's controls and waits for what it leads to.
    @MainActor
    private func open(_ control: XCUIElement, toShow content: XCUIElement) {
        use(control) { content.waitForExistence(timeout: 15) }
    }

    /// Taps one of the player's controls until that has worked. While the video plays they fade away, though a test can't tell,
    /// and then the first tap only brings them back. On a busy Mac they're gone again before a second one, unless it comes with
    /// the first.
    @MainActor
    private func use(_ control: XCUIElement, until hasWorked: () -> Bool) {
        for attempt in 0..<8 {
            if control.exists { if attempt % 2 == 0 { control.tap() } else { control.doubleTap() } }
            if hasWorked() { return }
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

    /// Trades the theater for the window. While the video plays, the player's buttons may have faded, but not the video.
    @MainActor
    private func leaveTheater(in app: XCUIApplication, picture name: String) {
        let leave = anything("Leave theater", in: app)
        leave.tap()
        XCTAssert(app.otherElements["Video"].firstMatch.waitForExistence(timeout: Self.patience))
        XCTAssert(leave.waitForNonExistence(timeout: Self.patience))
        let window = picture(name, describing: app)
        XCTAssert(window?.showsSunsetInPlayer != false, "The window should be back where the viewer is looking")
    }

    // MARK: Looking around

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

    /// Whether the demo's sunset is ahead, as bright as it was drawn. Its glow by itself is paler.
    var showsSunset: Bool { showsSunset(horizon: 200) }

    /// Whether it's ahead in the system's player, which takes some light away while its controls are up.
    var showsSunsetInPlayer: Bool { showsSunset(horizon: 175) }

    /// Looks for a deep blue sky, and below it an orange horizon at least this bright.
    private func showsSunset(horizon: Double) -> Bool {
        let ahead = (2..<26).map { colors(columns: 20..<44, rows: $0..<$0 + 1) }
        guard let sky = ahead.firstIndex(where: { $0.contains { $0.blue > 75 && $0.blue > $0.red * 1.25 } }),
            let sun = ahead.firstIndex(where: { $0.contains { $0.red > horizon && $0.red > $0.blue * 1.5 } })
        else { return false }
        return sky < sun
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
