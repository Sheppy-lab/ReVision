// Temporary. Takes the place of ReVisionApp.swift: the same app, but it uses itself, and tells what happens when the
// theater closes. .github/screenshots.py photographs it.
import AVFoundation
import ReVisionCore
import SwiftUI
import UIKit

enum SceneID {
    static let main = "main"
    static let remote = "remote"
    static let theater = "theater"
}

@main
struct ProbeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(id: SceneID.main) {
            MainWindow()
                .environment(model)
                .modifier(Watched(name: "main"))
                .onAppear { Script.start(model) }
        }
        .defaultSize(width: 1280, height: 800)

        WindowGroup(id: SceneID.remote) {
            RemoteWindow()
                .environment(model)
                .modifier(Watched(name: "remote"))
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        ImmersiveSpace(id: SceneID.theater) {
            TheaterSpace()
                .environment(model)
                .modifier(Watched(name: "space"))
        }
        .immersionStyle(selection: .constant(model.immersionStyle), in: .mixed, .full, AppModel.allAround)
    }
}

/// What a view can ask of the system.
struct Actions {
    var openWindow: OpenWindowAction
    var dismissWindow: DismissWindowAction
    var pushWindow: PushWindowAction
    var openImmersiveSpace: OpenImmersiveSpaceAction
    var dismissImmersiveSpace: DismissImmersiveSpaceAction
}

/// Tells when a view comes and goes, and lends its actions to the script.
struct Watched: ViewModifier {
    let name: String
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.pushWindow) private var pushWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear {
                Script.log("\(name): onAppear")
                Script.actions[name] = Actions(
                    openWindow: openWindow, dismissWindow: dismissWindow, pushWindow: pushWindow,
                    openImmersiveSpace: openImmersiveSpace, dismissImmersiveSpace: dismissImmersiveSpace)
            }
            .onDisappear { Script.log("\(name): onDisappear") }
            .onChange(of: scenePhase, initial: true) { Script.log("\(name): scenePhase \(scenePhase)") }
    }
}

enum Script {
    static var actions: [String: Actions] = [:]
    private static var hasStarted = false
    private static let began = Date.now

    static func log(_ text: String) {
        print("PROBE \(String(format: "%6.1f", Date.now.timeIntervalSince(began))) \(text)")
    }

    static func start(_ model: AppModel) {
        guard !hasStarted else { return }
        hasStarted = true
        for name in [
            UIScene.willConnectNotification, UIScene.didActivateNotification, UIScene.willDeactivateNotification,
            UIScene.willEnterForegroundNotification, UIScene.didEnterBackgroundNotification, UIScene.didDisconnectNotification,
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { notification in
                let role = (notification.object as? UIScene)?.session.role.rawValue ?? "-"
                MainActor.assumeIsolated { log("UIKit: \(name.rawValue) \(role)") }
            }
        }
        Task {
            await run(model)
            log("done")
            exit(0)
        }
    }

    private static func state(_ model: AppModel) {
        log("space \(model.space), main \(model.isMainWindowOpen ? "open" : "closed"), remote \(model.isRemoteOpen ? "open" : "closed"), playing \(model.playback.isPlaying)")
    }

    private static func shoot(_ name: String, after seconds: Double, _ model: AppModel) async {
        try? await Task.sleep(for: .seconds(seconds))
        log("picture \(name)")
        state(model)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/\(name)")!)
        request.httpMethod = "POST"
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func run(_ model: AppModel) async {
        try? await model.library.importVideo(from: URL.documentsDirectory.appending(path: "sunsetdemo1.mp4"))
        guard let sunset = model.library.items.first else { return log("no video") }
        await shoot("79-library", after: 4, model)

        log("--- 1. into the theater, and out the way the app does it")
        model.play(sunset, inTheater: true)
        await shoot("80-theater", after: 12, model)
        log("remote: dismissImmersiveSpace")
        await actions["remote"]?.dismissImmersiveSpace()
        log("dismissImmersiveSpace returned")
        await shoot("81-left", after: 12, model)
        if !model.isMainWindowOpen {
            log("--- the window isn't back. Does a change wake it up?")
            model.playback.togglePlaying()
            await shoot("82-after-pausing", after: 10, model)
        }
        if !model.isMainWindowOpen {
            log("--- still not. Opening it from the remote")
            actions["remote"]?.openWindow(id: SceneID.main)
            await shoot("83-opened-from-the-remote", after: 10, model)
        }

        log("--- 2. the window first, then the remote goes, then the space")
        if model.isRemoteOpen { actions["main"]?.dismissWindow(id: SceneID.remote) }
        model.space = .closed
        try? await Task.sleep(for: .seconds(3))
        model.enterTheater()
        await shoot("84-theater-again", after: 12, model)
        log("remote: openWindow main")
        actions["remote"]?.openWindow(id: SceneID.main)
        await shoot("85-window-first", after: 5, model)
        log("main: dismissWindow remote, dismissImmersiveSpace")
        actions["main"]?.dismissWindow(id: SceneID.remote)
        await actions["main"]?.dismissImmersiveSpace()
        log("dismissImmersiveSpace returned")
        await shoot("86-left", after: 10, model)

        log("--- 3. pushing the remote in the window's place")
        model.space = .theater
        log("main: openImmersiveSpace")
        _ = await actions["main"]?.openImmersiveSpace(id: SceneID.theater)
        log("main: pushWindow remote")
        actions["main"]?.pushWindow(id: SceneID.remote)
        await shoot("87-pushed", after: 10, model)
        log("remote: dismissWindow remote")
        actions["remote"]?.dismissWindow(id: SceneID.remote)
        await shoot("88-popped", after: 6, model)
        log("main: dismissImmersiveSpace")
        await actions["main"]?.dismissImmersiveSpace()
        log("dismissImmersiveSpace returned")
        await shoot("89-left", after: 10, model)
    }
}
