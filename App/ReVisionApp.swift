import ReVisionCore
import SwiftUI

@main
struct ReVisionApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(id: SceneID.main) {
            MainWindow()
                .environment(model)
        }
        .defaultSize(width: 1280, height: 800)
        // After the Digital Crown has closed the theater, this opens while the remote is still there. Left to itself,
        // visionOS would put it right in front of that, just as low and just as tilted.
        .defaultWindowPlacement { _, context in
            WindowPlacement(context.windows.first { $0.id == SceneID.remote }.map { .above($0) })
        }

        // The controls while a video fills the theater. The system puts this one within arm's reach. It would do for a
        // `Window`, of which there's only ever one, but asking for that again before it's there ends the app.
        WindowGroup(id: SceneID.remote) {
            RemoteWindow()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        ImmersiveSpace(id: SceneID.theater) {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(model.immersionStyle), in: .mixed, .full, AppModel.allAround)
    }
}

enum SceneID {
    static let main = "main"
    static let remote = "remote"
    static let theater = "theater"
}
