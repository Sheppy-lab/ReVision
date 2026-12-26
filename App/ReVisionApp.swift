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

        // The controls while a video fills the theater. The system puts this one within arm's reach.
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
