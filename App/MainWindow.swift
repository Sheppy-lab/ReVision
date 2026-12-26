import ReVisionCore
import SwiftUI

/// The app's main window: the library, YouTube and settings, or the video that's playing.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    private var actions = SceneActions()
    @State private var tab = Tabs.library
    @State private var isClosed = false

    private enum Tabs {
        case library, youTube, settings
    }

    var body: some View {
        Group {
            if isClosed {
                EmptyView()
            } else if model.playback.item != nil {
                PlayerView()
            } else {
                TabView(selection: $tab) {
                    Tab("Library", systemImage: "square.stack.fill", value: .library) { LibraryView() }
                    Tab("YouTube", systemImage: "globe", value: .youTube) { BrowseView() }
                    Tab("Settings", systemImage: "gearshape.fill", value: .settings) { SettingsView() }
                }
            }
        }
        .background {
            WindowWatcher { name in
                model.stage.opened(.main, name: name)
                Task { await model.stage.handOverToRemote(with: actions) }
            } whenClosed: {
                isClosed = true
            }
        }
        .onChange(of: model.stage.request) {
            if !isClosed, let request = model.stage.takeRequest() { Task { await model.stage.enterTheater(request, with: actions) } }
        }
    }
}
