import Foundation
import Testing

@testable import ReVisionCore

@MainActor
struct StageTests {
    @Test func theTheaterTakesTheWindowsPlace() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying)

        headset.leave()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying)
    }

    /// At every moment, and however long the windows take.
    @Test(arguments: [0.1, 1.2, 2.5], [0.1, 0.5, 4])
    func theDigitalCrownLeadsBackToThePausedVideo(windowGoes: Double, windowComes: Double) async {
        for moment in stride(from: 0.0, through: 6, by: 0.1) {
            let headset = PretendHeadset(pace: .init(windowComes: windowComes, windowGoes: windowGoes, spaceGoes: windowGoes / 2))
            await headset.start()
            headset.watchInTheater()
            await headset.pass(seconds: 1 + moment)  // a second is what the space takes
            headset.pressDigitalCrown()
            await headset.pass(seconds: 40)
            #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
        }
    }

    @Test func tappingTheScreenBringsBackOneRemote() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.closeWindow(.remote)
        await headset.pass(seconds: 2)
        #expect(headset.whatIsOpen == ["theater"] && headset.isPlaying)
        for _ in 0..<5 {
            headset.tapScreen()
            await headset.pass(seconds: 0.05)
        }
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.mishaps.isEmpty, "\(headset)")

        // Opening the app from the Home View does the same, rather than leave an empty window in front of the video.
        headset.closeWindow(.remote)
        await headset.pass(seconds: 2)
        headset.openFromHomeView()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test func leavingBeforeTheTheaterIsThereWorksToo() async {
        let headset = PretendHeadset(pace: .init(windowComes: 0.1, spaceComes: 4))
        await headset.start()
        headset.chooseSurroundings()
        await headset.pass(seconds: 0.5)
        headset.watchInTheater()
        await headset.pass(seconds: 1)  // the remote is there already
        headset.leave()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying && headset.problems.isEmpty, "\(headset)")
    }

    @Test func theTheaterUsesSurroundingsThatAreStillComing() async {
        let headset = PretendHeadset(pace: .init(spaceComes: 3))
        await headset.start()
        headset.chooseSurroundings()
        await headset.pass(seconds: 0.5)
        headset.watchInTheater()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying, "\(headset)")
        headset.pressDigitalCrown()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying, "\(headset)")
    }

    @Test func withoutTheSpaceTheVideoGoesOnInTheWindow() async {
        let headset = PretendHeadset()
        headset.refusesSpaces = true
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying && headset.stage.space == .closed, "\(headset)")

        // Unless that closes in the same moment.
        headset.watchInTheater()
        await headset.pass(seconds: 0.05)
        headset.closeWindow(.main)
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen.isEmpty && !headset.isPlaying, "\(headset)")
    }

    /// Whatever people do, and however fast: there's always a way on, and never two of anything.
    @Test func fiveHundredEveningsEndWell() async {
        for seed in 0..<500 as Range<UInt64> {
            var dice = Dice(seed: seed)
            let headset = PretendHeadset(
                pace: .init(
                    windowComes: .random(in: 0.05...4, using: &dice), windowGoes: .random(in: 0.05...2.5, using: &dice),
                    spaceComes: .random(in: 0.2...4, using: &dice), spaceGoes: .random(in: 0.1...1, using: &dice)))
            headset.countsWhatIsGoing = .random(using: &dice)
            await headset.start()
            for _ in 0..<Int.random(in: 1...10, using: &dice) {
                [
                    headset.watchInTheater, headset.watchInTheater, headset.leave, headset.pressDigitalCrown, headset.tapScreen,
                    headset.chooseSurroundings, headset.turnOffSurroundings, headset.openFromHomeView,
                    { headset.closeWindow(.main) }, { headset.closeWindow(.remote) }, { headset.isOutOfSorts = true },
                ].randomElement(using: &dice)!()
                await headset.pass(seconds: .random(in: 0...1, using: &dice) * .random(in: 0...6, using: &dice))
            }
            await headset.pass(seconds: 60)
            #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "Evening \(seed): \(headset)")
        }
    }
}

/// Stands in for visionOS, for the app's views, and for whoever wears the headset. It has the habits that visionOS showed in
/// the simulator: everything takes a while, an app's last scene can't be closed, and the Digital Crown doesn't ask.
@MainActor
private final class PretendHeadset: StageActions, @MainActor CustomStringConvertible {
    /// How many seconds everything takes.
    struct Pace {
        var windowComes = 0.5
        var windowGoes = 0.5
        var spaceComes = 1.0
        var spaceGoes = 0.5
    }

    private enum State { case closed, coming, open, going }

    private(set) var stage: Stage!
    private(set) var isPlaying = false
    /// What should never happen, not even for a moment.
    private(set) var mishaps: [String] = []
    var refusesSpaces = false
    /// Whether the next space won't open, for reasons of visionOS's own.
    var isOutOfSorts = false
    /// Whether a scene that's about to go still counts when visionOS makes sure that it isn't closing the last one.
    var countsWhatIsGoing = true

    private let clock = PretendClock()
    private let pace: Pace
    private var windows: [String: (kind: Stage.Window, state: State)] = [:]
    private var space = State.closed
    /// Whether the viewer has closed a window since one last opened. Then it's fine if none is left.
    private var viewerClosedWindow = false
    /// The window that the viewer has just asked for. Until it's there the app doesn't know, and may open one as well.
    private var surprise: String?
    private var story: [String] = []

    init(pace: Pace = Pace()) {
        self.pace = pace
        stage = Stage(
            play: { [unowned self] in isPlaying = true }, pause: { [unowned self] in isPlaying = false },
            start: { [clock] in clock.start($0) }, sleep: { [clock] in await clock.sleep(for: $0) })
    }

    func start() async {
        open(.main)
        await pass(seconds: 10)
        story = []
    }

    func pass(seconds: Double) async { await clock.pass(.seconds(seconds)) }

    // MARK: How it ended

    var whatIsOpen: Set<String> {
        var all = Set(windows.values.map(\.kind.rawValue))
        if space != .closed { all.insert(stage.space == .theater ? "theater" : "surroundings") }
        return all
    }

    /// What's wrong with how things are now that everything has settled.
    var problems: [String] {
        let isTheater = stage.space == .theater
        var problems: [String] = []
        if windows.isEmpty, !viewerClosedWindow { problems.append("no window") }
        // Whoever closes the main window in the moment it's back is left with the remote, and can close that too.
        let isLastOne = windows.count == 1 && viewerClosedWindow
        if windows.values.contains(where: { $0.kind == (isTheater ? .main : .remote) }), isTheater || !isLastOne { problems.append("the wrong window") }
        if windows.isEmpty, !isTheater, isPlaying { problems.append("sound from nowhere") }
        if (space == .open) != (stage.space != .closed) { problems.append("the space is \(space)") }
        if stage.isLeaving { problems.append("still leaving") }
        return problems
    }

    var description: String {
        "\(whatIsOpen.sorted()), \(stage.space), playing: \(isPlaying), \(problems + mishaps), after \(story.joined(separator: ", "))"
    }

    private func tell(_ event: String) {
        story.append("\(event) at \(clock.now)")
    }

    // MARK: What the viewer does

    func watchInTheater() {
        guard hasOpen(.main), stage.space != .theater else { return }
        tell("theater")
        stage.askForTheater(whilePlaying: true)
        isPlaying = false  // the system's player pauses when it loses the video
        guard let request = stage.takeRequest() else { return mishaps.append("no request") }
        clock.start { [self] in await stage.enterTheater(request, with: self) }
    }

    func leave() {
        guard hasOpen(.remote), !stage.isLeaving, stage.space == .theater else { return }
        tell("leave")
        stage.askToLeave()
        clock.start { [self] in await stage.leaveTheater(with: self) }
    }

    func tapScreen() {
        guard space == .open, stage.space == .theater else { return }
        tell("tap")
        if stage.hasRemote { isPlaying.toggle() } else { clock.start { [self] in await stage.openRemote(with: self) } }
    }

    func pressDigitalCrown() {
        guard space == .open else { return }
        tell("Digital Crown")
        clock.start { [self] in await closeSpace() }
    }

    func chooseSurroundings() {
        guard hasOpen(.main), stage.space == .closed else { return }
        tell("surroundings")
        clock.start { [self] in await stage.openBackdrop(with: self) }
    }

    func turnOffSurroundings() {
        guard hasOpen(.main), stage.space == .backdrop else { return }
        tell("no surroundings")
        clock.start { [self] in await closeSpace() }
    }

    func openFromHomeView() {
        guard windows.isEmpty else { return }  // otherwise it only brings those to the front
        tell("opened from the Home View")
        surprise = bring(.main)
    }

    func closeWindow(_ kind: Stage.Window) {
        guard let name = windows.first(where: { $0.value == (kind, .open) })?.key else { return }
        tell("closed the \(kind)")
        viewerClosedWindow = true
        windows[name]?.state = .going
        after(0.2) { self.gone(name) }
    }

    // MARK: What visionOS does

    func open(_ kind: Stage.Window) {
        if !isNeeded(kind) { mishaps.append("asked for the \(kind) for nothing at \(clock.now)") }
        bring(kind)
    }

    private func isNeeded(_ kind: Stage.Window) -> Bool { (stage.space == .theater && !stage.isLeaving) == (kind == .remote) }

    @discardableResult
    private func bring(_ kind: Stage.Window) -> String {
        let name = UUID().uuidString
        windows[name] = (kind, .coming)
        if windows.contains(where: { $0.key != name && $0.key != surprise && $0.value.kind == kind && $0.value.state != .going }) {
            mishaps.append("a second \(kind) at \(clock.now)")
        }
        after(pace.windowComes) { [self] in
            windows[name]?.state = .open
            if name == surprise { surprise = nil }
            viewerClosedWindow = false
            stage.opened(kind, name: name)
            // What its view does first.
            switch kind {
            case .main: clock.start { [self] in await stage.handOverToRemote(with: self) }
            case .remote: noticeRemoteLeftBehind()
            }
        }
        return name
    }

    func close(_ kind: Stage.Window) {
        if isNeeded(kind) { mishaps.append("closed the \(kind) although it's needed at \(clock.now)") }
        for (name, window) in windows where window == (kind, .open) {
            let others = windows.filter { $0.key != name && ($0.value.state == .open || $0.value.state == .going && countsWhatIsGoing) }
            guard !others.isEmpty || space == .open || space == .going && countsWhatIsGoing else { return }
            windows[name]?.state = .going
            after(pace.windowGoes) { self.gone(name) }
        }
    }

    func openSpace() async -> Bool {
        guard space == .closed, !refusesSpaces, !isOutOfSorts else {
            isOutOfSorts = false
            return false
        }
        space = .coming
        await clock.sleep(for: .seconds(pace.spaceComes))
        space = .open
        stage.openedSpace()
        await clock.sleep(for: .seconds(0.05))
        return true
    }

    func closeSpace() async {
        guard space == .open else { return }
        space = .going
        await clock.sleep(for: .seconds(pace.spaceGoes))
        space = .closed
        noticeNothingLeft()
        stage.closedSpace()
        noticeRemoteLeftBehind()
    }

    private func gone(_ name: String) {
        windows[name] = nil
        noticeNothingLeft()
        stage.closedWindow(name: name)
        if !stage.hasWindows, stage.space == .backdrop { clock.start { [self] in await closeSpace() } }  // what the space's view does
    }

    /// Without anything open an app is in the background, and may not get to open a window.
    private func noticeNothingLeft() {
        if windows.isEmpty, space == .closed, !viewerClosedWindow { mishaps.append("nothing left at \(clock.now)") }
    }

    /// What the remote's view does.
    private func noticeRemoteLeftBehind() {
        if stage.space != .theater, hasOpen(.remote) { clock.start { [self] in await stage.handOverToMain(with: self) } }
    }

    private func hasOpen(_ kind: Stage.Window) -> Bool { windows.values.contains { $0 == (kind, .open) } }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        clock.start { [clock] in
            await clock.sleep(for: .seconds(seconds))
            action()
        }
    }
}

/// Time that only passes while everyone's asleep, so that a whole evening takes no more than a moment.
@MainActor
private final class PretendClock {
    private(set) var now = Duration.zero
    private var awake = 0
    private var sleepers: [(end: Duration, wake: CheckedContinuation<Void, Never>)] = []

    func start(_ work: @escaping @MainActor () async -> Void) {
        awake += 1
        Task {
            await work()
            awake -= 1
        }
    }

    /// Only for work that this clock has started.
    func sleep(for duration: Duration) async {
        awake -= 1
        await withCheckedContinuation { sleepers.append((now + duration, $0)) }
    }

    func pass(_ duration: Duration) async {
        let end = now + duration
        while true {
            while awake > 0 { await Task.yield() }
            guard let next = sleepers.indices.min(by: { sleepers[$0].end < sleepers[$1].end }), sleepers[next].end <= end else { break }
            let sleeper = sleepers.remove(at: next)
            now = sleeper.end
            awake += 1
            sleeper.wake.resume()
        }
        now = end
    }
}

/// The same numbers every time, so that an evening that went wrong can be watched again.
private struct Dice: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var bits = state
        bits = (bits ^ (bits >> 30)) &* 0xBF58_476D_1CE4_E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
        return bits ^ (bits >> 31)
    }
}
