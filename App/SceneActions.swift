import ReVisionCore
import SwiftUI

/// What the app's views can ask of visionOS.
struct SceneActions: DynamicProperty, StageActions {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    func open(_ window: Stage.Window) { openWindow(id: window.rawValue) }

    func close(_ window: Stage.Window) { dismissWindow(id: window.rawValue) }

    func openSpace(_ style: Stage.Style) async -> Bool { await openImmersiveSpace(id: TheaterSpace.id(for: style)) == .opened }

    func closeSpace() async { await dismissImmersiveSpace() }
}

/// Tells what its window is called, and when that has closed. SwiftUI doesn't if the window has shown the system's player: then
/// its views live on where nobody sees them, and would react to whatever the app does next.
struct WindowWatcher: UIViewRepresentable {
    let whenOpened: (_ name: String) -> Void
    var whenClosed: () -> Void = {}

    func makeUIView(context: Context) -> Watcher { Watcher(whenOpened: whenOpened, whenClosed: whenClosed) }

    func updateUIView(_ view: Watcher, context: Context) {}

    final class Watcher: UIView {
        private let whenOpened: (String) -> Void
        private let whenClosed: () -> Void

        init(whenOpened: @escaping (String) -> Void, whenClosed: @escaping () -> Void) {
            (self.whenOpened, self.whenClosed) = (whenOpened, whenClosed)
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("Not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(closed), name: UIScene.didDisconnectNotification, object: scene)
            whenOpened(scene.session.persistentIdentifier)
        }

        @objc private func closed() { whenClosed() }
    }
}
