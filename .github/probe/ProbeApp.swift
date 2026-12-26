// Temporary. Takes the place of ReVisionApp.swift, shows the big screen in many ways, one after another,
// and has .github/screenshots.py photograph each of them.
import AVFoundation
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
        .immersionStyle(selection: .constant(model.immersionStyle), in: .mixed, .full, AppModel.allAround)

        ImmersiveSpace(id: "bare") {
            BareSpace(bare: bare)
        }
        .immersionStyle(selection: .constant(bare.style), in: .mixed, .full, .progressive(0.01...1, initialAmount: 1))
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
            print("PROBE bare space: \(await openImmersiveSpace(id: "bare"))")
            await bare.run()
            await dismissImmersiveSpace()
            await theater()
            print("PROBE done")
            exit(0)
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
        await shoot("60-default", scene, after: 6)
        preferences.viewing.surroundings = .void
        await shoot("63-void", scene)
        preferences.viewing.surroundings = .stars
        await shoot("64-stars", scene)
        preferences.viewing = ViewingSettings(surroundings: .dusk)
        await shoot("65-dusk", scene)
        preferences.viewing.apply(.frontRow)
        await shoot("66-front-row", scene)
        model.playback.open(reef, at: 0)
        await shoot("70-reef", scene, after: 6)
        model.playback.open(desert, at: 0)
        await shoot("71-desert", scene, after: 6)
    }
}

struct BareSpace: View {
    let bare: Bare

    var body: some View {
        RealityView { content in content.add(bare.root) }
            .preferredSurroundingsEffect(bare.effect)
    }
}

@Observable
final class Bare {
    var isFull = false
    var isProgressive = false
    var effect: SurroundingsEffect?
    var style: any ImmersionStyle {
        if isProgressive { return .progressive(0.01...1, initialAmount: 1) }
        return isFull ? .full : .mixed
    }
    @ObservationIgnored let root = Entity()
    @ObservationIgnored private var player = AVPlayer()

    private func file(_ name: String) -> URL { URL.documentsDirectory.appending(path: "\(name).mp4") }

    private func play(_ asset: AVAsset) -> AVPlayer {
        player.pause()
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.play()
        return player
    }

    private var sunset: AVPlayer { play(AVURLAsset(url: file("sunsetdemo1"))) }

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

    /// Which way up the frames for the glow are.
    private func read(_ name: String) async {
        let reader = FrameReader()
        for _ in 0..<100 {
            if let frame = reader.nextFrame(of: player) {
                CVPixelBufferLockBaseAddress(frame, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
                let (start, row) = (CVPixelBufferGetBaseAddress(frame)!, CVPixelBufferGetBytesPerRow(frame))
                func color(_ y: Int) -> String {
                    let pixel = start + y * row + 8 * 4
                    return [2, 1, 0].map { "\(pixel.load(fromByteOffset: $0, as: UInt8.self))" }.joined(separator: " ")
                }
                print("PROBE frame of \(name): top \(color(1)) middle \(color(9)) bottom \(color(16))")
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        reader.stop()
    }

    func run() async {
        root.position = [0, 1.4, -3]
        show(screen(play(AVURLAsset(url: file("turned")))))
        await shoot("20-turned", root, after: 6)
        await read("the turned one")
        let turned = VideoMaterial(avPlayer: play(AVURLAsset(url: file("turned"))))
        show(ModelEntity(mesh: .generatePlane(width: 1.78, height: 1), materials: [turned]))
        await shoot("21-turned-material", root, after: 6)
        show(screen(sunset))
        await shoot("01-flat", root, after: 6)
        await read("the usual one")
        isFull = true
        await shoot("02-flat-full", root)
        effect = .dim(intensity: 1)
        await shoot("03-flat-full-dim-1", root)
        effect = nil
        await shoot("04-flat-full-nil-again", root)
        effect = .colorMultiply(Color(white: 1))
        await shoot("05-flat-full-times-white", root)
        effect = nil

        do {
            let reef = try await PlayableAsset.make(from: file("reefdemo180"), layout: VideoLayout(eyes: .sideBySide, shape: .dome180))
            let desert = try await PlayableAsset.make(from: file("desertde360"), layout: VideoLayout(shape: .sphere360))
            root.position = [0, 1.6, 0]
            isProgressive = true
            show(screen(play(reef)) { $0.desiredImmersiveViewingMode = .progressive })
            await shoot("10-180-progressive", root, after: 6)
            effect = .colorMultiply(Color(white: 1))
            await shoot("11-180-progressive-times-white", root)
            show(screen(play(desert)) { $0.desiredImmersiveViewingMode = .progressive })
            await shoot("12-360-progressive-times-white", root)
        } catch {
            print("PROBE immersive failed: \(error)")
        }
        for child in Array(root.children) { child.removeFromParent() }
        player.pause()
    }
}

func shoot(_ name: String, _ root: Entity, after seconds: Double = 4, quietly: Bool = false) async {
    try? await Task.sleep(for: .seconds(seconds))
    print("PROBE \(name)")
    if !quietly { describe(root) }
    var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/\(name)")!)
    request.httpMethod = "POST"
    _ = try? await URLSession.shared.data(for: request)
}

func describe(_ entity: Entity) {
    let place = "at \(entity.position(relativeTo: nil)) scale \(entity.scale(relativeTo: nil).x) enabled \(entity.isEnabledInHierarchy)"
    if let video = entity.components[VideoPlayerComponent.self] {
        print("    system screen \(place): size \(video.playerScreenSize) picture \(video.screenVideoDimension) seen \(video.viewingMode.map { "\($0)" } ?? "-") \(video.immersiveViewingMode.map { "\($0)" } ?? "-") status \(video.currentRenderingStatus)")
        if let player = video.avPlayer {
            print("      player \(player.timeControlStatus.rawValue) at \(player.currentTime().seconds) item \(player.currentItem?.status.rawValue ?? -1) \(player.currentItem?.presentationSize ?? .zero) \(String(describing: player.currentItem?.error))")
        }
    }
    if let model = entity.components[ModelComponent.self] {
        print("    mesh \(model.materials.first.map { String(describing: type(of: $0)) } ?? "bare") \(place)")
    }
    for child in entity.children { describe(child) }
}
