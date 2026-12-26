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

        ImmersiveSpace(id: TheaterSpace.id(for: .mixed)) {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(model.stage.tellStyle().immersionStyle), in: .mixed, .full)
        .immersiveEnvironmentBehavior(.coexist)  // the room may as well be Mount Hood

        // Videos that are all around. The room is hidden until the viewer turns the Digital Crown.
        ImmersiveSpace(id: TheaterSpace.id(for: .progressive)) {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(.progressive(0.01...1, initialAmount: 1)), in: .progressive(0.01...1, initialAmount: 1))
    }
}

extension Stage.Style {
    /// For the space that has a choice.
    fileprivate var immersionStyle: any ImmersionStyle { self == .full ? .full : .mixed }
}
