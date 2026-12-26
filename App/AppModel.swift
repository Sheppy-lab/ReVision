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

    let preferences: Preferences
    let library: Library
    let mac: MacConnection
    let downloads: DownloadCenter
    let playback: Playback
    let browser = Browser()

    var space = Space.closed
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

    /// Dimming the room keeps it visible. Everything else replaces it.
    var immersionStyle: any ImmersionStyle {
        let isImmersiveVideo = space == .theater && playback.layout.shape != .screen
        return preferences.viewing.surroundings == .room && !isImmersiveVideo ? .mixed : .full
    }

    func play(_ item: LibraryItem, fromStart: Bool = false) {
        browser.pause()
        playback.open(item, at: fromStart ? 0 : item.resumeTime)
    }
}
