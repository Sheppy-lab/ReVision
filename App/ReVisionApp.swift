import ReVisionCore
import SwiftUI

@main
struct ReVisionApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(id: Stage.Window.main.rawValue) {
            MainWindow()
                .environment(model)
        }
        .defaultSize(width: 1280, height: 800)
        // After the Digital Crown has closed the theater, this opens while the remote is still there. Left to itself,
        // visionOS would put it right in front of that, just as low and just as tilted. A remote that has only just closed
        // is on the list too, though, and asking for a place above that one ends the app.
        .defaultWindowPlacement { _, context in
            let remotes = context.windows.filter { $0.id == Stage.Window.remote.rawValue }
            return WindowPlacement(model.stage.hasRemote && remotes.count == 1 ? .above(remotes[0]) : nil)
        }

        // The controls while a video fills the theater. The system puts this one within arm's reach. It would do for a
        // `Window`, of which there's only ever one, but asking for that again before it's there ends the app.
        WindowGroup(id: Stage.Window.remote.rawValue) {
            RemoteWindow()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        ImmersiveSpace(id: TheaterSpace.id) {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(model.stage.tellStyle().immersionStyle), in: .mixed, .full, .fromAllAround)
        .immersiveEnvironmentBehavior(.coexist)  // the room may as well be Mount Hood
    }
}

extension Stage.Style {
    fileprivate var immersionStyle: any ImmersionStyle {
        switch self {
        case .mixed: .mixed
        case .full: .full
        // On visionOS 26, a space that opens after a progressive one is progressive as well, and the room stays black.
        case .progressive: if #available(visionOS 27, *) { .fromAllAround } else { .full }
        }
    }
}

extension ImmersionStyle where Self == ProgressiveImmersionStyle {
    /// Hides the room at first.
    fileprivate static var fromAllAround: ProgressiveImmersionStyle { .progressive(0.01...1, initialAmount: 1) }
}
