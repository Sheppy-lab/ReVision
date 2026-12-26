import Foundation
import Observation

/// What only a view can ask of visionOS.
@MainActor
public protocol StageActions {
    func open(_ window: Stage.Window)
    /// Closes every window of a kind. visionOS doesn't while nothing else of the app is open.
    func close(_ window: Stage.Window)
    /// Returns whether it worked.
    func openSpace() async -> Bool
    func closeSpace() async
}

/// Keeps track of what's open, and has the main window and the big screen with its remote take each other's place.
///
/// Whatever is asked of visionOS takes a while, up to seconds. Until then anything can happen: people tap again, open the app
/// from the Home View, or press the Digital Crown, which closes the space without asking. So nothing here is asked for twice,
/// and every step first looks at whether it's still needed.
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
    /// The windows that are open, by what visionOS calls them.
    private var windows: [String: Window] = [:]

    /// What's been asked for and isn't there yet.
    @ObservationIgnored private var coming: Set<Window> = []
    /// What's been asked to close and isn't gone yet, by how many are seeing to that.
    @ObservationIgnored private var going: [Window: Int] = [:]

    @ObservationIgnored private let play: () -> Void
    @ObservationIgnored private let pause: () -> Void
    @ObservationIgnored private let start: (@escaping @MainActor () async -> Void) -> Void
    @ObservationIgnored private let sleep: @MainActor (Duration) async -> Void

    /// Tests have a clock of their own, which has to know of everything that's going on: hence `start` and `sleep`.
    public init(
        play: @escaping () -> Void, pause: @escaping () -> Void,
        start: @escaping (@escaping @MainActor () async -> Void) -> Void = { work in Task { await work() } },
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        (self.play, self.pause, self.start, self.sleep) = (play, pause, start, sleep)
    }

    public var hasWindows: Bool { !windows.isEmpty }
    public var hasRemote: Bool { isOpen(.remote) }

    private func isOpen(_ window: Window) -> Bool { windows.values.contains(window) }

    /// The remote goes with the big screen, and the main window with everything else.
    private func isNeeded(_ window: Window) -> Bool { (space == .theater && !isLeaving) == (window == .remote) }

    // MARK: What the viewer asks for

    public func askForTheater(whilePlaying isPlaying: Bool) {
        guard space != .theater else { return }
        request = Request(needsSpace: space == .closed, wasPlaying: isPlaying)
        space = .theater  // takes the picture out of the window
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
        guard windows.removeValue(forKey: name) != nil else { return }
        // Closing the last window ends the sound too, unless the picture is in the theater.
        if windows.isEmpty, space != .theater { pause() }
    }

    public func openedSpace() {
        if space == .closed { space = .backdrop }
    }

    public func closedSpace() {
        // Unless the main window has taken over, the viewer pressed the Digital Crown and is off to somewhere else.
        if space == .theater, !isLeaving || windows.isEmpty { pause() }
        (space, isLeaving) = (.closed, false)
    }

    // MARK: Taking each other's place

    /// Puts the surroundings behind the main window.
    public func openBackdrop(with actions: some StageActions) async {
        guard space == .closed else { return }
        space = .backdrop  // already, so that the theater doesn't open a second space if it's asked for in the meantime
        if await !actions.openSpace() { space = .closed }
    }

    /// Swaps the main window for the big screen and its remote.
    public func enterTheater(_ request: Request, with actions: some StageActions) async {
        let isOpen = if request.needsSpace { await actions.openSpace() } else { true }
        if isOpen {
            start { await self.handOverToRemote(with: actions) }
        } else {
            space = .closed  // the video goes back to where it was
        }
        guard request.wasPlaying else { return }
        // Taking a video out of the system's player pauses it. So does the Digital Crown, and then it stays that way.
        await sleep(.milliseconds(300))
        if space == .theater || !isOpen && hasWindows { play() }
    }

    /// The main window has nothing to show while the big screen is up. It's also what opens when someone has closed the remote
    /// and then opens ReVision from the Home View.
    public func handOverToRemote(with actions: some StageActions) async {
        guard space == .theater else { return }
        start { await self.open(.remote, with: actions) }
        await close(.main, with: actions)
        await open(.main, with: actions)  // only if it's needed after all, because the Digital Crown was quicker
    }

    /// The Digital Crown and another app's space close the theater without the remote, which is of no use by itself.
    public func handOverToMain(with actions: some StageActions) async {
        guard space != .theater else { return }
        await open(.main, with: actions)
        await close(.remote, with: actions)
    }

    /// Brings the remote back if it was closed.
    public func openRemote(with actions: some StageActions) async {
        await open(.remote, with: actions)
    }

    /// Trades the big screen and its remote for the main window.
    public func leaveTheater(with actions: some StageActions) async {
        // visionOS puts a new window right in front of one that's already open, and the remote sits low. With the remote gone,
        // the window comes to where the viewer is looking. But if the Digital Crown closes the space in the meantime, there's
        // no time to lose: once an app has nothing open, it's in the background and can't open a window.
        start { await self.close(.remote, with: actions) }
        await wait(atMost: 10) { !isOpen(.remote) || !isLeaving }
        await open(.main, with: actions)
        for _ in 0..<40 where isLeaving {
            await actions.closeSpace()  // more than once, because it's no use while the space is still opening
            await sleep(.milliseconds(250))
        }
    }

    /// Opens a window unless it's there or on its way, and returns once it's there.
    private func open(_ window: Window, with actions: some StageActions) async {
        await wait(atMost: 15) { going[window, default: 0] == 0 }  // one that's about to go won't do
        if !isOpen(window), isNeeded(window), coming.insert(window).inserted {
            actions.open(window)
            await wait(atMost: 20) { isOpen(window) }
            coming.remove(window)
        } else {
            await wait(atMost: 20) { isOpen(window) || !coming.contains(window) }
        }
    }

    /// Closes a window, and returns once it's gone or needed after all.
    private func close(_ window: Window, with actions: some StageActions) async {
        going[window, default: 0] += 1
        for _ in 0..<40 where isOpen(window) && !isNeeded(window) {
            actions.close(window)  // more than once, because it's no use until something else is open
            await sleep(.milliseconds(250))
        }
        await wait(atMost: 3) { !isOpen(window) }  // it may be about to go all the same
        going[window, default: 1] -= 1
    }

    private func wait(atMost seconds: Int, until isDone: () -> Bool) async {
        for _ in 0..<seconds * 20 where !isDone() { await sleep(.milliseconds(50)) }
    }
}
