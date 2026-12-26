import ReVisionCore
import SwiftUI

/// The app's ordinary window: the library, YouTube and settings, or the video that's playing.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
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
        .background { ClosingWatcher { isClosed = true } }
        .onChange(of: model.theaterRequest) {
            if !isClosed, let request = model.takeTheaterRequest() { Task { await enterTheater(request) } }
        }
        .task { await makeWay() }
    }

    /// With the big screen up and its remote closed, opening ReVision from the Home View brings this window. All it could
    /// show is an empty pane in front of the video, so it hands over to the remote.
    private func makeWay() async {
        guard isInTheWay else { return }
        if model.windows.count < 2 { openWindow(id: SceneID.remote) }
        while isInTheWay, !isClosed, !Task.isCancelled {
            dismissWindow(id: SceneID.main)
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private var isInTheWay: Bool { model.space == .theater && !model.isLeaving }

    /// Swaps this window for the big screen and its remote.
    private func enterTheater(_ request: AppModel.TheaterRequest) async {
        if request.needsSpace, await openImmersiveSpace(id: SceneID.theater) != .opened {
            model.space = .closed  // the video goes back to where it was
        } else {
            openWindow(id: SceneID.remote)
            dismissWindow(id: SceneID.main)
        }
        // Taking a video out of the system's player pauses it.
        if request.wasPlaying {
            try? await Task.sleep(for: .milliseconds(300))
            model.playback.player.play()
        }
    }
}

/// Tells when its window has closed. SwiftUI doesn't if the window has shown the system's player: then its views live on
/// where nobody sees them, and would react to whatever the app does next.
private struct ClosingWatcher: UIViewRepresentable {
    let whenClosed: () -> Void

    func makeUIView(context: Context) -> Watcher { Watcher(whenClosed: whenClosed) }

    func updateUIView(_ view: Watcher, context: Context) {}

    final class Watcher: UIView {
        private let whenClosed: () -> Void

        init(whenClosed: @escaping () -> Void) {
            self.whenClosed = whenClosed
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("Not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(closed), name: UIScene.didDisconnectNotification, object: scene)
        }

        @objc private func closed() { whenClosed() }
    }
}
