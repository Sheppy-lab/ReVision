import ReVisionCore
import SwiftUI

/// Everything the app's windows share.
@Observable
final class AppModel {
    /// What the immersive space is being used for.
    enum Space {
        case closed
        /// Only the surroundings, behind the app's ordinary windows.
        case backdrop
        /// The big screen.
        case theater
    }

    /// Someone asked for the big screen. The main window sees to it, because only views can open spaces.
    struct TheaterRequest: Equatable {
        let id = UUID()
        var needsSpace: Bool
        var wasPlaying: Bool
    }

    let preferences: Preferences
    let library: Library
    let mac: MacConnection
    let downloads: DownloadCenter
    let playback: Playback
    let browser = Browser()

    var space = Space.closed
    private(set) var theaterRequest: TheaterRequest?
    /// Goes up each time the viewer asks for the screen to come to them.
    var recentering = 0
    var isMainWindowOpen = false
    var isRemoteOpen = false

    init() {
        let folder = URL.applicationSupportDirectory
        preferences = Preferences()
        do {
            library = Library(store: try LibraryStore(root: folder.appending(path: "Library")))
        } catch {
            fatalError("ReVision can't create its library folder: \(error)")
        }
        mac = MacConnection()
        downloads = DownloadCenter(
            library: library, mac: mac, preferences: preferences, file: folder.appending(path: "downloads.json"))
        playback = Playback(library: library, preferences: preferences)
    }

    /// Whether a 180° or 360° video takes the place of the screen and what's around it.
    var isVideoAllAround: Bool { space == .theater && playback.layout.shape != .screen }

    /// Hides everything else at first, and turning the Digital Crown lets the room back in.
    static let allAround = ProgressiveImmersionStyle.progressive(0.01...1, initialAmount: 1)

    /// Dimming the room keeps it visible. Everything else replaces it.
    var immersionStyle: any ImmersionStyle {
        if isVideoAllAround { return Self.allAround }
        return preferences.viewing.surroundings == .room ? .mixed : .full
    }

    func play(_ item: SavedVideo, fromStart: Bool = false, inTheater: Bool = false) {
        browser.pause()
        playback.open(item, at: fromStart ? 0 : item.resumeTime)
        if inTheater { enterTheater() }
    }

    func enterTheater() {
        guard space != .theater else { return }
        theaterRequest = TheaterRequest(needsSpace: space == .closed, wasPlaying: playback.isPlaying)
        space = .theater  // takes the picture out of the window
    }
}
