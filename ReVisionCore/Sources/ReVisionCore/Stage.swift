import Foundation
import Observation

/// What only a view can ask of visionOS.
@MainActor
public protocol StageActions {
    func open(_ window: Stage.Window)
    /// Closes every window of a kind. visionOS doesn't while nothing else of the app is open.
    func close(_ window: Stage.Window)
    /// Returns whether it worked. Videos that are all around have a space of their own, and everything else shares one: on
    /// visionOS 26, a space that has once been progressive doesn't get the room back.
    func openSpace(_ style: Stage.Style) async -> Bool
    func closeSpace() async
}

/// Keeps track of what's open, and has the main window and the big screen with its remote take each other's place.
///
/// Whatever is asked of visionOS takes a while, up to seconds, and some of it is ignored. Until then anything can happen: people
/// tap again, open the app from the Home View, or press the Digital Crown, which closes the space without asking. So a window
/// is only asked for again when it's long overdue, closing is asked for until it has worked, and every step first looks at
/// whether it's still needed.
@MainActor @Observable
public final class Stage {
    public enum Window: String, Sendable {
        /// The library, YouTube and settings, or the video that's playing.
        case main
        /// The controls while a video fills the theater.
        case remote
    }

    /// What the immersive space is being used for.
    public enum Space: Sendable {
        case closed
        /// Only the surroundings, behind the main window.
        case backdrop
        /// The big screen.
        case theater
    }

    /// How much of the room is still there while the space is open.
    public enum Style: Sendable {
        /// All of it.
        case mixed
        /// None of it.
        case full
        /// As much as the viewer lets back in by turning the Digital Crown.
        case progressive

        /// The one that goes with these surroundings, or with a video that takes their place.
        public init(surroundings: ViewingSettings.Surroundings, shape: VideoLayout.Shape) {
            if shape == .screen {
                self = surroundings == .room ? .mixed : .full
            } else {
                self = .progressive
            }
        }
    }

    /// Someone asked for the big screen. The main window sees to it, because only views can open spaces.
    public struct Request: Equatable, Sendable {
        let id = UUID()
        var needsSpace: Bool
        var wasPlaying: Bool
    }

    public private(set) var space = Space.closed
    public private(set) var request: Request?
    /// Someone asked for the main window back. The theater sees to it.
    public private(set) var isLeaving = false
    /// The style that visionOS should be told of. It can lag behind `wantedStyle`.
    private(set) var style = Style.mixed
    /// The windows that are open, by what visionOS calls them.
    private var windows: [String: Window] = [:]

    /// What's been asked for and isn't there yet.
    @ObservationIgnored private var coming: Set<Window> = []
    /// What's been asked to close and isn't gone yet, by how many are seeing to that.
    @ObservationIgnored private var going: [Window: Int] = [:]
    /// How many are seeing to it that the space closes.
    @ObservationIgnored private var closers = 0
    /// Whether the space has been asked for and isn't there yet.
    @ObservationIgnored private var isOpeningSpace = false
    /// Whether the space is about to make way for the other one.
    @ObservationIgnored private(set) var isChangingSpace = false
    /// What visionOS calls the app's space while it's there.
    private var ownSpace: String?
    /// The spaces of the system's player. It opens one for a 180° or 360° video in the window, and closes it when that goes.
    @ObservationIgnored private var otherSpaces: Set<String> = []
    /// Whether the viewer wants surroundings. The last ones may still be closing when they do again.
    @ObservationIgnored private var wantsBackdrop = false
    /// The style that visionOS really knows of. It can lag behind `style`.
    @ObservationIgnored private var knownStyle = Style.mixed
    /// How many reasons there are to leave the style alone for now.
    @ObservationIgnored private var styleHolds = 0

    @ObservationIgnored private let play: () -> Void
    @ObservationIgnored private let pause: () -> Void
    @ObservationIgnored private let suitableStyle: (Space) -> Style
    @ObservationIgnored private let start: (@escaping @MainActor () async -> Void) -> Void
    @ObservationIgnored private let sleep: @MainActor (Duration) async -> Void

    /// Tests have a clock of their own, which has to know of everything that's going on: hence `start` and `sleep`.
    public init(
        play: @escaping () -> Void, pause: @escaping () -> Void, suitableStyle: @escaping (Space) -> Style,
        start: @escaping (@escaping @MainActor () async -> Void) -> Void = { work in Task { await work() } },
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        (self.play, self.pause, self.suitableStyle, self.start, self.sleep) = (play, pause, suitableStyle, start, sleep)
    }

    public var hasWindows: Bool { !windows.isEmpty }
    /// Whether the remote is there, and isn't about to go.
    public var hasRemote: Bool { isOpen(.remote) && going[.remote, default: 0] == 0 }

    private func isOpen(_ window: Window) -> Bool { windows.values.contains(window) }

    /// The remote goes with the big screen, and the main window with everything else.
    private func isNeeded(_ window: Window) -> Bool { (space == .theater && !isLeaving) == (window == .remote) }

    // MARK: What the viewer asks for

    public func askForTheater(whilePlaying isPlaying: Bool) {
        guard space != .theater else { return }
        request = Request(needsSpace: space == .closed, wasPlaying: isPlaying)
        space = .theater  // takes the picture out of the window
        wantsBackdrop = false  // the theater comes instead of any that are still to come
    }

    /// The request, for the first window that asks for it.
    public func takeRequest() -> Request? {
        defer { request = nil }
        return request
    }

    public func askToLeave() {
        if space == .theater { isLeaving = true }
    }

    // MARK: What visionOS says

    public func opened(_ window: Window, name: String) {
        windows[name] = window
    }

    public func closedWindow(name: String) {
        guard windows.removeValue(forKey: name) != nil, windows.isEmpty else { return }
        wantsBackdrop = false  // Some may still be waiting for the theater or other surroundings to close.
        if space != .theater { pause() }  // Closing the last window ends the sound too, unless the picture is on the big screen.
    }

    public func openedSpace(name: String) {
        if isOpeningSpace { ownSpace = name } else { otherSpaces.insert(name) }
    }

    public func closedSpace(name: String) {
        otherSpaces.remove(name)
        guard name == ownSpace else { return }
        ownSpace = nil
        if isChangingSpace, !isLeaving { return }
        isChangingSpace = false
        // Whoever leaves goes on watching in the window. The Digital Crown means that they're off to somewhere else.
        if space == .theater, !isLeaving || windows.isEmpty { pause() }
        (space, isLeaving) = (.closed, false)
    }

    // MARK: The space's style

    public var wantedStyle: Style { suitableStyle(space) }

    /// Whether the video belongs in the other space, because the viewer has corrected its shape or came from surroundings.
    public var needsOtherSpace: Bool { ownSpace != nil && isAllAround(style) != isAllAround(wantedStyle) }

    private func isAllAround(_ style: Style) -> Bool { style == .progressive }

    /// For the app's list of scenes, which is how visionOS learns of the style. SwiftUI goes through that when it gets round to it,
    /// and while the main window is changing, that can take a second.
    public func tellStyle() -> Style {
        knownStyle = style
        return style
    }

    /// Tells visionOS of another style, but only when it can take that. It loses a change that comes while the space is opening,
    /// and one that comes soon after another can leave everything black.
    public func updateStyle() {
        guard space != .closed, closers == 0, styleHolds == 0, style != wantedStyle, !needsOtherSpace else { return }
        style = wantedStyle
        holdStyle()
    }

    private func holdStyle() {
        styleHolds += 1
        start {
            await self.untilStyleIsKnown()
            await self.sleep(.seconds(2))
            self.styleHolds -= 1
            self.updateStyle()
        }
    }

    private func untilStyleIsKnown() async { await wait(atMost: 5) { knownStyle == style } }

    // MARK: Taking each other's place

    /// Puts the surroundings behind the main window.
    public func openBackdrop(with actions: some StageActions) async {
        wantsBackdrop = true
        await wait(atMost: 30) { closers == 0 }
        guard space == .closed, wantsBackdrop else { return }
        space = .backdrop  // already, so that the theater doesn't open a second space if it's asked for in the meantime
        if await !openSpace(with: actions) { failedToOpenSpace() }
    }

    /// Takes the surroundings away, unless the theater has them by now.
    public func closeBackdrop(with actions: some StageActions) async {
        wantsBackdrop = false
        await closeSpace(with: actions) { space == .backdrop && !wantsBackdrop }
    }

    /// Takes the surroundings away if nothing is in front of them any more. They'd leave the viewer stranded.
    public func closeDesertedBackdrop(with actions: some StageActions) async {
        await closeSpace(with: actions) { space == .backdrop && windows.isEmpty }
    }

    /// Swaps the main window for the big screen and its remote.
    public func enterTheater(_ request: Request, with actions: some StageActions) async {
        let isOpen = if request.needsSpace { await openSpace(with: actions) } else { await changeSpace(with: actions) }
        if isOpen {
            start { await self.handOverToRemote(with: actions) }
        } else {
            failedToOpenSpace()
        }
        guard request.wasPlaying else { return }
        // Taking a video out of the system's player pauses it. So does the Digital Crown, and then it stays that way.
        await sleep(.milliseconds(300))
        if space == .theater || !isOpen && hasWindows { play() }
    }

    /// The video goes back to the window, unless that has closed in the meantime.
    private func failedToOpenSpace() {
        if windows.isEmpty { pause() }
        (space, isLeaving) = (.closed, false)
    }

    /// The main window has nothing to show while the big screen is up. It's also what opens when someone has closed the remote
    /// and then opens ReVision from the Home View.
    public func handOverToRemote(with actions: some StageActions) async {
        guard isNeeded(.remote) else { return }
        await open(.remote, with: actions)  // first, so that the app always has something open
        await close(.main, with: actions)
    }

    /// The Digital Crown and another app's space close the theater without the remote, which is of no use by itself.
    public func handOverToMain(with actions: some StageActions) async {
        // Mostly once is enough. But the remote can't be closed if the viewer has closed the main window in the meantime.
        for _ in 0..<5 where space != .theater && isOpen(.remote) {
            await open(.main, with: actions)
            await close(.remote, with: actions)
        }
    }

    /// Trades the space for the other one if the video belongs there. Returns false if that didn't work, and there's none now.
    @discardableResult
    public func changeSpace(with actions: some StageActions) async -> Bool {
        guard needsOtherSpace, !isChangingSpace else { return true }
        isChangingSpace = true
        await closeSpace(with: actions) { needsOtherSpace }
        guard isChangingSpace else { return true }  // The viewer has left in the meantime, and may be back already.
        isChangingSpace = false
        guard ownSpace == nil else { return true }  // it fits again
        let isOpen = await openSpace(with: actions)
        if !isOpen { failedToOpenSpace() }
        return isOpen
    }

    /// Brings the remote back if it was closed.
    public func openRemote(with actions: some StageActions) async {
        await open(.remote, with: actions)
    }

    /// Trades the big screen and its remote for the main window.
    public func leaveTheater(with actions: some StageActions) async {
        // visionOS puts a new window right in front of one that's already open, and the remote sits low. With the remote gone,
        // the window comes to where the viewer is looking. But if the Digital Crown closes the space in the meantime, there's
        // no time to lose: visionOS puts an app that has nothing open to sleep right away, and then it can't ask for a window.
        start { await self.close(.remote, with: actions) }
        await wait(atMost: 10) { !isOpen(.remote) || !isLeaving }
        await open(.main, with: actions)
        await closeSpace(with: actions) { isLeaving }
    }

    private func openSpace(with actions: some StageActions) async -> Bool {
        styleHolds += 1
        style = wantedStyle
        await untilStyleIsKnown()  // The space opens in the one that visionOS knows, whatever it's told in the meantime.
        await sleep(.milliseconds(100))
        await wait(atMost: 10) { otherSpaces.isEmpty && !isOpeningSpace }  // visionOS only has room for one
        isOpeningSpace = true
        let isOpen = await actions.openSpace(style)
        isOpeningSpace = false
        holdStyle()
        styleHolds -= 1
        return isOpen
    }

    /// Whether visionOS has answered a request. Everyone who asks has their own, or they'd take each other's for theirs.
    private final class Answer { var isThere = false }

    private func closeSpace(with actions: some StageActions, while isUnwanted: () -> Bool) async {
        closers += 1
        // More than once, because it's no use while the space is still opening, and because visionOS doesn't always answer.
        for _ in 0..<40 where isUnwanted() {
            let answer = Answer()
            start {
                await actions.closeSpace()
                answer.isThere = true
            }
            await wait(atMost: 5) { answer.isThere || ownSpace == nil && !isOpeningSpace }
            await sleep(.milliseconds(250))
        }
        closers -= 1
        updateStyle()  // in case the space stays
    }

    /// Opens a window unless it's there or on its way, and returns once it's there or won't come.
    private func open(_ window: Window, with actions: some StageActions) async {
        await wait(atMost: 15) { going[window, default: 0] == 0 }  // one that's about to go won't do
        await wait(atMost: 25) { isOpen(window) || !coming.contains(window) }  // someone may have asked already, but in vain
        guard coming.insert(window).inserted else { return }
        for _ in 0..<3 where !isOpen(window) && isNeeded(window) {
            actions.open(window)
            await wait(atMost: 7) { isOpen(window) }
        }
        coming.remove(window)
    }

    /// Closes a window, and returns once it's gone or needed after all.
    private func close(_ window: Window, with actions: some StageActions) async {
        guard isOpen(window), !isNeeded(window) else { return }
        going[window, default: 0] += 1
        for _ in 0..<40 where isOpen(window) && !isNeeded(window) {
            actions.close(window)  // more than once, because it's no use until something else is open
            await sleep(.milliseconds(250))
        }
        await wait(atMost: 10) { !isOpen(window) }  // it may be about to go all the same
        going[window, default: 1] -= 1
    }

    private func wait(atMost seconds: Int, until isDone: () -> Bool) async {
        for _ in 0..<seconds * 100 where !isDone() { await sleep(.milliseconds(10)) }
    }
}
