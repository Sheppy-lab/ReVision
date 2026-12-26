// Temporary. Takes the place of ReVisionApp.swift, shows the big screen in many ways, one after another,
// and has .github/screenshots.py photograph each of them.
import AVFoundation
import Network
import RealityKit
import ReVisionCore
import SwiftUI

let probedScene = TheaterScene()

enum SceneID {
    static let main = "main"
    static let remote = "remote"
    static let theater = "theater"
}

@main
struct ProbeApp: App {
    @State private var model = AppModel()
    @State private var bare = Bare()

    var body: some SwiftUI.Scene {
        WindowGroup(id: SceneID.main) {
            ProbeWindow(bare: bare).environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }

        WindowGroup(id: SceneID.remote) {
            RemoteWindow().environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        ImmersiveSpace(id: SceneID.theater) {
            TheaterSpace().environment(model)
        }
        .immersionStyle(selection: .constant(model.immersionStyle), in: .mixed, .full)

        ImmersiveSpace(id: "bare") {
            BareSpace(bare: bare)
        }
        .immersionStyle(selection: .constant(bare.style), in: .mixed, .full)
    }
}

struct ProbeWindow: View {
    let bare: Bare
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("Probe").padding().task {
            await look()
            print("PROBE bare space: \(await openImmersiveSpace(id: "bare"))")
            await bare.run()
            await dismissImmersiveSpace()
            await theater()
            print("PROBE done")
            exit(0)
        }
    }

    private func look() async {
        for (name, kind) in [("with text", NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_revision._tcp", domain: nil)), ("plain", .bonjour(type: "_revision._tcp", domain: "local."))] {
            let browser = NWBrowser(for: kind, using: .tcp)
            browser.stateUpdateHandler = { state in print("PROBE bonjour \(name): \(state)") }
            browser.browseResultsChangedHandler = { results, _ in print("PROBE bonjour \(name): \(results)") }
            browser.start(queue: .main)
            try? await Task.sleep(for: .seconds(6))
            browser.cancel()
        }
    }

    private func ready(_ name: String, _ layout: VideoLayout) async -> SavedVideo? {
        do {
            try await model.library.importVideo(from: URL.documentsDirectory.appending(path: "\(name).mp4"))
        } catch {
            print("PROBE can't import \(name): \(error)")
        }
        guard let id = model.library.items.first(where: { $0.title == name })?.id else { return nil }
        model.library.update(id) { $0.layout = layout }
        return model.library.items.first { $0.id == id }
    }

    private func theater() async {
        guard let sunset = await ready("sunsetdemo1", VideoLayout()),
            let reef = await ready("reefdemo180", VideoLayout(eyes: .sideBySide, shape: .dome180)),
            let desert = await ready("desertde360", VideoLayout(shape: .sphere360))
        else { return }
        let (preferences, scene) = (model.preferences, probedScene.root)
        model.playback.open(sunset, at: 0)
        model.enterTheater()
        print("PROBE theater: \(await openImmersiveSpace(id: SceneID.theater))")
        openWindow(id: SceneID.remote)
        await shoot("20-default", scene, after: 6)
        preferences.viewing.glow = 0
        await shoot("21-no-glow", scene)
        preferences.viewing.dimming = 0
        await shoot("22-no-dimming", scene)
        preferences.viewing = ViewingSettings(surroundings: .void)
        await shoot("23-void", scene)
        preferences.viewing.surroundings = .stars
        await shoot("24-stars", scene)
        preferences.viewing.surroundings = .dusk
        await shoot("25-dusk", scene)
        preferences.viewing.apply(.frontRow)
        await shoot("26-front-row", scene)
        preferences.viewing.surroundings = .room
        await shoot("27-front-row-room", scene)
        preferences.viewing = ViewingSettings()
        await shoot("28-default-again", scene)
        model.playback.open(reef, at: 0)
        await shoot("30-reef", scene, after: 6)
        model.playback.open(desert, at: 0)
        await shoot("31-desert", scene, after: 6)
    }
}

struct BareSpace: View {
    let bare: Bare

    var body: some View {
        RealityView { content in content.add(bare.root) }
            .preferredSurroundingsEffect(bare.isDimmed ? .dim(intensity: 0.7) : nil)
    }
}

@Observable
final class Bare {
    var isFull = false
    var isDimmed = false
    var style: any ImmersionStyle { isFull ? .full : .mixed }
    @ObservationIgnored let root = Entity()
    @ObservationIgnored private var player = AVPlayer()

    private var file: URL { URL.documentsDirectory.appending(path: "sunsetdemo1.mp4") }

    private func newPlayer() -> AVPlayer {
        player.pause()
        player = AVPlayer(url: file)
        player.play()
        return player
    }

    private func show(_ entity: Entity) {
        for child in Array(root.children) { child.removeFromParent() }
        root.addChild(entity)
    }

    private func screen(_ player: AVPlayer, _ change: (inout VideoPlayerComponent) -> Void = { _ in }) -> Entity {
        var component = VideoPlayerComponent(avPlayer: player)
        change(&component)
        let entity = Entity()
        entity.components.set(component)
        return entity
    }

    func run() async {
        root.position = [0, 1.4, -3]
        show(screen(newPlayer()))
        await shoot("01-bare", root, after: 6)
        isDimmed = true
        await shoot("02-dimmed", root)
        isDimmed = false
        isFull = true
        await shoot("03-full", root)
        isFull = false

        show(screen(newPlayer()) { $0.desiredViewingMode = .stereo })
        await shoot("04-stereo", root)
        show(screen(newPlayer()) { $0.desiredImmersiveViewingMode = .portal })
        await shoot("05-portal", root)
        let scaled = screen(newPlayer())
        scaled.scale = SIMD3(repeating: 2.5)
        show(scaled)
        await shoot("06-scaled", root)

        // The screen is there before there's anything to play.
        let empty = AVPlayer()
        show(screen(empty))
        try? await Task.sleep(for: .seconds(1))
        empty.replaceCurrentItem(with: AVPlayerItem(url: file))
        empty.play()
        await shoot("07-late", root)
        empty.pause()

        // Someone else reads the frames too, the way the glow does.
        let shared = newPlayer()
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 32,
            kCVPixelBufferHeightKey as String: 18,
        ])
        shared.currentItem?.add(output)
        show(screen(shared))
        let reading = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(66))
                let time = output.itemTime(forHostTime: CACurrentMediaTime())
                if output.hasNewPixelBuffer(forItemTime: time) { _ = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) }
            }
        }
        await shoot("08-shared", root)
        reading.cancel()

        let touchable = screen(newPlayer())
        touchable.components.set(InputTargetComponent())
        touchable.components.set(CollisionComponent(shapes: [.generateBox(width: 1.78, height: 1, depth: 0.01)]))
        show(touchable)
        await shoot("09-touchable", root)

        show(ModelEntity(mesh: .generatePlane(width: 1.78, height: 1), materials: [VideoMaterial(avPlayer: newPlayer())]))
        await shoot("10-material", root)
        for child in Array(root.children) { child.removeFromParent() }
        player.pause()
    }
}

func shoot(_ name: String, _ root: Entity, after seconds: Double = 4) async {
    try? await Task.sleep(for: .seconds(seconds))
    print("PROBE \(name)")
    describe(root)
    var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/\(name)")!)
    request.httpMethod = "POST"
    _ = try? await URLSession.shared.data(for: request)
}

func describe(_ entity: Entity) {
    let place = "at \(entity.position(relativeTo: nil)) scale \(entity.scale(relativeTo: nil)) enabled \(entity.isEnabledInHierarchy) bounds \(entity.visualBounds(relativeTo: nil).extents)"
    if let video = entity.components[VideoPlayerComponent.self] {
        print("    system screen \(place) children \(entity.children.count)")
        print("      size \(video.playerScreenSize) picture \(video.screenVideoDimension) seen \(String(describing: video.viewingMode)) \(String(describing: video.immersiveViewingMode)) status \(video.currentRenderingStatus)")
        if let player = video.avPlayer {
            print("      player \(player.timeControlStatus.rawValue) at \(player.currentTime().seconds) item \(player.currentItem?.status.rawValue ?? -1) \(player.currentItem?.presentationSize ?? .zero) \(String(describing: player.currentItem?.error))")
        }
    }
    if let model = entity.components[ModelComponent.self] {
        print("    mesh \(model.materials.first.map { String(describing: type(of: $0)) } ?? "bare") \(place)")
    }
    for child in entity.children { describe(child) }
}
