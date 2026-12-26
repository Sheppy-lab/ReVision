// Temporary. Takes the place of ReVisionApp.swift: the same app, but it uses itself, and tells what happens when the
// theater closes. .github/screenshots.py photographs it. With "crown" among its arguments it only enters the theater,
// for CrownTests.swift to take it from there.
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
        .defaultWindowPlacement { _, context in
            let remote = context.windows.first { $0.id == Stage.Window.remote.rawValue }
            Script.log("placing the window: the remote is \(model.stage.hasRemote ? "there" : "gone"), \(remote == nil ? "not " : "")on the list")
            return WindowPlacement(model.stage.hasRemote ? remote.map { .above($0) } : nil)
        }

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
        .immersiveContentBrightness(Light.shared.brightness)
    }
}

/// How bright the space claims to be.
@Observable
final class Light {
    static let shared = Light()
    var brightness = ImmersiveContentBrightness.automatic
}

/// What a view can ask of the system.
struct Actions: StageActions {
    var openWindow: OpenWindowAction
    var dismissWindow: DismissWindowAction
    var openImmersiveSpace: OpenImmersiveSpaceAction
    var dismissImmersiveSpace: DismissImmersiveSpaceAction

    func open(_ window: Stage.Window) { openWindow(id: window.rawValue) }
    func close(_ window: Stage.Window) { dismissWindow(id: window.rawValue) }
    func openSpace() async -> Bool { await openImmersiveSpace(id: SceneID.theater) == .opened }
    func closeSpace() async { await dismissImmersiveSpace() }
}

/// Tells when a view comes and goes, and lends its actions to the script.
struct Watched: ViewModifier {
    let name: String
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear {
                Script.log("\(name): onAppear")
                Script.actions[name] = Actions(
                    openWindow: openWindow, dismissWindow: dismissWindow,
                    openImmersiveSpace: openImmersiveSpace, dismissImmersiveSpace: dismissImmersiveSpace)
            }
            .onDisappear { Script.log("\(name): onDisappear") }
            .onChange(of: scenePhase, initial: true) { Script.log("\(name): scenePhase \(scenePhase)") }
    }
}

enum Script {
    static var actions: [String: Actions] = [:]
    private static var hasStarted = false
    private static var lines: [String] = []
    private static let began = Date.now

    static func log(_ text: String) {
        lines.append("\(String(format: "%6.1f", Date.now.timeIntervalSince(began))) \(text)")
        print("PROBE \(lines.last!)")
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
            if ProcessInfo.processInfo.arguments.contains("crown") {
                await crown(model)
            } else if ProcessInfo.processInfo.arguments.contains("eyes") {
                await eyes(model)
                log("done")
                exit(0)
            } else if ProcessInfo.processInfo.arguments.contains("leaving") {
                await leaving(model)
                log("done")
                exit(0)
            } else {
                await run(model)
                log("done")
                exit(0)
            }
        }
    }

    private static func state(_ model: AppModel) {
        let windows = UIApplication.shared.connectedScenes.count { $0.session.role.rawValue == "UIWindowSceneSessionRoleApplication" }
        log("space \(model.stage.space), \(windows) windows, remote \(model.stage.hasRemote), playing \(model.playback.isPlaying) at \(Int(model.playback.time))")
    }

    private static func send(_ name: String, _ text: String? = nil) async {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/\(name)")!)
        request.httpMethod = "POST"
        request.httpBody = text.map { Data($0.utf8) }
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func shoot(_ name: String, after seconds: Double, _ model: AppModel) async {
        try? await Task.sleep(for: .seconds(seconds))
        log("picture \(name)")
        state(model)
        await send(name)
    }

    private static func ready(_ name: String, _ layout: VideoLayout, _ model: AppModel) async -> SavedVideo? {
        if !model.library.items.contains(where: { $0.title == name }) {
            do {
                try await model.library.importVideo(from: URL.documentsDirectory.appending(path: "\(name).mp4"))
            } catch {
                log("can't import \(name): \(error)")
            }
        }
        guard let id = model.library.items.first(where: { $0.title == name })?.id else { return nil }
        model.library.update(id) { $0.layout = layout }
        return model.library.items.first { $0.id == id }
    }

    private static func crown(_ model: AppModel) async {
        guard let sunset = await ready("sunsetdemo1", VideoLayout(), model) else { return }
        model.play(sunset, inTheater: true)
        let way = ProcessInfo.processInfo.arguments.last!
        var sent = 0
        while true {
            try? await Task.sleep(for: .seconds(2))
            guard lines.count > sent else { continue }
            state(model)
            sent = lines.count
            await send("log-\(way)", lines.joined(separator: "\n"))
        }
    }

    /// Enters the theater a few times. TheaterScene has been changed to tell what it hears about the viewer.
    private static func eyes(_ model: AppModel) async {
        guard let sunset = await ready("sunsetdemo1", VideoLayout(), model) else { return log("nothing to do") }
        for (number, surroundings) in ([.room, .dusk, .room] as [ViewingSettings.Surroundings]).enumerated() {
            model.preferences.viewing = ViewingSettings(width: 1.3, distance: 1.6, elevation: -4)
            model.preferences.viewing.surroundings = surroundings
            log("--- visit \(number + 1), \(surroundings)")
            model.play(sunset, inTheater: true)
            try? await Task.sleep(for: .seconds(14))
            await shoot("eyes-\(ProcessInfo.processInfo.arguments.last!)-\(number)-\(surroundings)", after: 0, model)
            model.stage.askToLeave()
            try? await Task.sleep(for: .seconds(7))
        }
    }

    /// Leaves the theater from one kind of surroundings, with the video running or over.
    private static func leaving(_ model: AppModel) async {
        guard let number = Int(ProcessInfo.processInfo.arguments.last ?? ""), let sunset = await ready("sunsetdemo1", VideoLayout(), model)
        else { return log("nothing to do") }
        let surroundings = ([.room, .void, .stars, .dusk] as [ViewingSettings.Surroundings])[number / 2]
        let isOver = number % 2 == 1
        var viewing = ViewingSettings(width: 13, distance: 8, elevation: 8, curve: 0.6)
        viewing.surroundings = surroundings
        model.preferences.viewing = viewing
        let name = "\(40 + number)-\(surroundings)-\(isOver ? "over" : "playing")"
        log("--- \(name)")
        model.play(sunset, inTheater: true)
        try? await Task.sleep(for: .seconds(10))
        if isOver {
            model.playback.seek(to: model.playback.duration - 1)
            try? await Task.sleep(for: .seconds(5))
        }
        state(model)
        model.stage.askToLeave()
        await shoot(name, after: 10, model)
    }

    private static func run(_ model: AppModel) async {
        guard let sunset = await ready("sunsetdemo1", VideoLayout(), model), let captioned = await ready("captioned", VideoLayout(), model)
        else { return }
        let preferences = model.preferences
        preferences.viewing = ViewingSettings()

        log("--- into the theater")
        model.play(sunset, inTheater: true)
        await shoot("10-theater", after: 12, model)

        log("--- twenty steps of a slider")
        for step in 0..<20 {
            preferences.viewing.width = 4.5 + Float(step) * 0.05
            try? await Task.sleep(for: .milliseconds(100))
        }

        log("--- the remote, closed and then asked for three times at once, and once more")
        actions["space"]?.dismissWindow(id: SceneID.remote)
        try? await Task.sleep(for: .seconds(5))
        state(model)
        let space = actions["space"]!
        for _ in 0..<3 { Task { await model.stage.openRemote(with: space) } }
        await shoot("11-remote", after: 8, model)
        Task { await model.stage.openRemote(with: space) }
        await shoot("12-remote-again", after: 4, model)

        log("--- captions on a bent screen")
        preferences.showsCaptions = true
        model.playback.open(captioned, at: 5)
        for (name, viewing) in [
            ("13-front-row", ViewingSettings(width: 13, distance: 8, elevation: 8, curve: 0.6)),
            ("14-cinema-curved", ViewingSettings(width: 12, distance: 12, elevation: 4, curve: 1)),
            ("15-close-curved", ViewingSettings(width: 13, distance: 4, elevation: 8, curve: 1)),
        ] {
            preferences.viewing = viewing
            await shoot(name, after: 8, model)
        }
        preferences.viewing = ViewingSettings()

        log("--- leaving, and the space closes before the window is there")
        model.playback.player.play()
        try? await Task.sleep(for: .seconds(1))
        state(model)
        model.stage.askToLeave()
        try? await Task.sleep(for: .milliseconds(100))
        await actions["space"]?.dismissImmersiveSpace()
        state(model)
        await shoot("20-closed", after: 10, model)

        log("--- a backdrop, then the theater from there")
        model.playback.close()
        preferences.viewing.surroundings = .stars
        await model.stage.openBackdrop(with: actions["main"]!)
        await shoot("21-backdrop", after: 8, model)
        model.play(sunset, inTheater: true)
        await shoot("22-theater", after: 10, model)

        log("--- nothing but the screen, and someone opens the app from the Home View")
        actions["space"]?.dismissWindow(id: SceneID.remote)
        await shoot("30-alone", after: 6, model)
        log("knock now")
        await shoot("31-knocked", after: 45, model)
    }
}
