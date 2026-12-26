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
            guard Script.placesAbove, let remote = context.windows.first(where: { $0.id == SceneID.remote }) else { return WindowPlacement(nil) }
            return WindowPlacement(.above(remote))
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
    }
}

/// What a view can ask of the system.
struct Actions {
    var openWindow: OpenWindowAction
    var dismissWindow: DismissWindowAction
    var openImmersiveSpace: OpenImmersiveSpaceAction
    var dismissImmersiveSpace: DismissImmersiveSpaceAction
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
    static var placesAbove = false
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
            } else {
                await run(model)
                log("done")
                exit(0)
            }
        }
    }

    private static func state(_ model: AppModel) {
        log("space \(model.space), \(model.windows.count) windows, playing \(model.playback.isPlaying) at \(Int(model.playback.time))")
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

    private static func run(_ model: AppModel) async {
        guard let sunset = await ready("sunsetdemo1", VideoLayout(), model),
            let reef = await ready("reefdemo180", VideoLayout(eyes: .sideBySide, shape: .dome180), model),
            let desert = await ready("desertde360", VideoLayout(shape: .sphere360), model)
        else { return }
        let preferences = model.preferences

        log("--- the light in each place")
        await shoot("59-room", after: 4, model)
        model.play(sunset, inTheater: true)
        await shoot("60-default", after: 12, model)
        preferences.viewing.dimming = 0
        await shoot("61-no-dimming", after: 4, model)
        preferences.viewing.dimming = 0.7
        preferences.viewing.surroundings = .void
        await shoot("63-void", after: 5, model)
        preferences.viewing.surroundings = .stars
        await shoot("64-stars", after: 5, model)
        preferences.viewing.surroundings = .dusk
        await shoot("65-dusk", after: 5, model)
        preferences.viewing.apply(.frontRow)
        await shoot("66-front-row", after: 5, model)
        preferences.viewing.surroundings = .room
        await shoot("67-front-row-room", after: 5, model)
        model.playback.open(reef, at: 0)
        await shoot("70-reef", after: 8, model)
        model.playback.open(desert, at: 0)
        await shoot("71-desert", after: 8, model)

        log("--- leaving while it plays")
        preferences.viewing = ViewingSettings()
        model.playback.open(sunset, at: 0)
        await shoot("80-theater", after: 8, model)
        model.leaveTheater()
        await shoot("81-left-playing", after: 15, model)

        log("--- in from the player, paused, and out again")
        model.playback.player.pause()
        try? await Task.sleep(for: .seconds(2))
        model.enterTheater()
        await shoot("82-theater-paused", after: 12, model)
        model.leaveTheater()
        await shoot("83-left-paused", after: 15, model)

        log("--- the system closes the space, and the window goes above the remote")
        placesAbove = true
        model.enterTheater()
        try? await Task.sleep(for: .seconds(12))
        state(model)
        await actions["remote"]?.dismissImmersiveSpace()
        await shoot("84-closed-above", after: 12, model)

        log("--- the system closes the space, and the window goes wherever")
        placesAbove = false
        model.enterTheater()
        try? await Task.sleep(for: .seconds(12))
        state(model)
        await actions["remote"]?.dismissImmersiveSpace()
        await shoot("85-closed", after: 12, model)

        log("--- closing the window in front of a backdrop")
        model.playback.close()
        _ = await actions["main"]?.openImmersiveSpace(id: SceneID.theater)
        await shoot("86-backdrop", after: 8, model)
        actions["main"]?.dismissWindow(id: SceneID.main)
        try? await Task.sleep(for: .seconds(8))
        state(model)
    }
}
