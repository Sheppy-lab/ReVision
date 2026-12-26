import ReVisionCore
import SwiftUI

/// Everything the app's windows share.
@Observable
final class AppModel {
    let preferences: Preferences
    let library: Library
    let mac: MacConnection
    let downloads: DownloadCenter
    let playback: Playback
    let stage: Stage
    let browser = Browser()
    let headphones = HeadphoneControls()

    /// Goes up each time the viewer asks for the screen to come to them.
    var recentering = 0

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
        stage = Stage(
            play: { [playback] in playback.player.play() }, pause: { [playback] in playback.pause() },
            suitableStyle: { [playback, preferences] space in
                Stage.Style(surroundings: preferences.viewing.surroundings, shape: space == .theater ? playback.layout.shape : .screen)
            })
        followScenes()
    }

    func play(_ item: SavedVideo, fromStart: Bool = false, inTheater: Bool = false) {
        browser.pause()
        playback.open(item, at: fromStart ? 0 : item.resumeTime)
        if inTheater { enterTheater() }
    }

    func enterTheater() {
        guard stage.space != .theater else { return }
        recentering += 1  // a backdrop knows where the viewer was when it opened, and they may have moved since
        stage.askForTheater(whilePlaying: playback.isPlaying)
    }

    /// Listens to UIKit, because SwiftUI doesn't always say when something has closed: a window that's showing the
    /// system's player never gets its `onDisappear`. Windows tell for themselves when they open, and which one they are.
    private func followScenes() {
        for (name, isOpen) in [(UIScene.willConnectNotification, true), (UIScene.didDisconnectNotification, false)] {
            // Without a queue this runs right away, so the stage never takes a scene that's gone for an open one.
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                let scene = notification.object as? UIScene
                MainActor.assumeIsolated {
                    if let session = scene?.session { self?.changed(session, isOpen: isOpen) }
                }
            }
        }
    }

    private func changed(_ session: UISceneSession, isOpen: Bool) {
        switch (session.role.rawValue, isOpen) {
        case ("UIWindowSceneSessionRoleApplication", false):
            stage.closedWindow(name: session.persistentIdentifier)
        case ("UISceneSessionRoleImmersiveSpaceApplication", true):
            stage.openedSpace(name: session.persistentIdentifier)
        case ("UISceneSessionRoleImmersiveSpaceApplication", false):
            stage.closedSpace(name: session.persistentIdentifier)
            if stage.space == .closed { headphones.turnOff() }
        default:
            break  // the system has some of its own
        }
    }
}
