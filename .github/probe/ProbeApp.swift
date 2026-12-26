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
    static let placesAbove = ProcessInfo.processInfo.arguments.contains("above")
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

        log("--- the light, by how bright the space claims to be")
        preferences.viewing.glow = 0
        model.play(sunset, inTheater: true)
        await shoot("10-room", after: 12, model)
        preferences.viewing.surroundings = .void
        let levels: [(String, ImmersiveContentBrightness)] = [
            ("automatic", .automatic), ("bright", .bright), ("dim", .dim), ("dark", .dark), ("custom-1", .custom(1)), ("custom-0", .custom(0)),
        ]
        for (index, (name, level)) in levels.enumerated() {
            Light.shared.brightness = level
            await shoot("\(11 + index)-void-\(name)", after: 6, model)
        }
        Light.shared.brightness = .automatic
        model.playback.open(reef, at: 0)
        await shoot("20-reef-automatic", after: 8, model)
        Light.shared.brightness = .dark
        await shoot("21-reef-dark", after: 6, model)
        Light.shared.brightness = .automatic
        model.playback.open(desert, at: 0)
        await shoot("22-desert-automatic", after: 8, model)

        log("--- out, and back in from the player, again and again")
        preferences.viewing = ViewingSettings()
        model.playback.open(sunset, at: 0)
        await shoot("30-theater", after: 8, model)
        for visit in 1...3 {
            model.leaveTheater()
            await shoot("3\(visit)-window", after: 12, model)
            model.enterTheater()
            await shoot("3\(visit)-theater", after: 12, model)
        }

        log("--- the app itself closes the space without asking for the window")
        await actions["remote"]?.dismissImmersiveSpace()
        await shoot("40-closed", after: 12, model)

        log("--- closing the window in front of a backdrop")
        model.playback.close()
        _ = await actions["main"]?.openImmersiveSpace(id: SceneID.theater)
        await shoot("41-backdrop", after: 8, model)
        actions["main"]?.dismissWindow(id: SceneID.main)
        try? await Task.sleep(for: .seconds(8))
        state(model)
    }
}
