import ReVisionCore
import SwiftUI

/// The app's ordinary window: the library, YouTube and settings, or the video that's playing.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var tab = Tabs.library

    private enum Tabs {
        case library, youTube, settings
    }

    var body: some View {
        Group {
            if model.playback.item != nil {
                PlayerView()
            } else {
                TabView(selection: $tab) {
                    Tab("Library", systemImage: "square.stack.fill", value: .library) { LibraryView() }
                    Tab("YouTube", systemImage: "globe", value: .youTube) { BrowseView() }
                    Tab("Settings", systemImage: "gearshape.fill", value: .settings) { SettingsView() }
                }
            }
        }
        .onChange(of: model.theaterRequest) { _, request in
            if let request { Task { await enterTheater(request) } }
        }
        .onAppear { model.isMainWindowOpen = true }
        .onDisappear {
            model.isMainWindowOpen = false
            // Closing the window should end the sound too, unless the picture just moved to the theater.
            if model.space != .theater { model.playback.player.pause() }
        }
    }

    /// Swaps this window for the big screen and its remote.
    private func enterTheater(_ request: AppModel.TheaterRequest) async {
        if request.needsSpace, await openImmersiveSpace(id: SceneID.theater) != .opened {
            model.space = .closed
            return
        }
        openWindow(id: SceneID.remote)
        dismissWindow(id: SceneID.main)
        // Taking a video out of the system's player pauses it.
        if request.wasPlaying {
            try? await Task.sleep(for: .milliseconds(300))
            model.playback.player.play()
        }
    }
}
