import ReVisionCore
import SwiftUI

/// The app's ordinary window: the library, YouTube and settings, or the video that's playing.
struct MainWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.playback.item != nil {
                PlayerView()
            } else {
                TabView {
                    Tab("Library", systemImage: "square.stack.fill") { LibraryView() }
                    Tab("YouTube", systemImage: "globe") { BrowseView() }
                    Tab("Settings", systemImage: "gearshape.fill") { SettingsView() }
                }
            }
        }
        .onAppear { model.isMainWindowOpen = true }
        .onDisappear { model.isMainWindowOpen = false }
    }
}
