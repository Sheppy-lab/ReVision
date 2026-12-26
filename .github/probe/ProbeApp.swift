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
        .immersionStyle(selection: .constant(model.immersionStyle), in: .mixed, .full)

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
        preferences.viewing.dimming = 0
        await shoot("61-no-dimming", scene)
        preferences.viewing = ViewingSettings(glow: 1)
        await shoot("62-full-glow", scene)
        preferences.viewing.surroundings = .void
        await shoot("63-void", scene)
        preferences.viewing.surroundings = .stars
        await shoot("64-stars", scene)
        preferences.viewing = ViewingSettings(surroundings: .dusk)
        await shoot("65-dusk", scene)
        preferences.viewing.apply(.frontRow)
        await shoot("66-front-row", scene)
        preferences.viewing.surroundings = .room
        await shoot("67-front-row-room", scene)
        preferences.viewing = ViewingSettings()
        await shoot("68-default-again", scene)
        model.playback.togglePlaying()
        preferences.viewing.curve = 0.5
        await shoot("69-curved-while-paused", scene)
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

    private func smallOutput(_ attributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 32, kCVPixelBufferHeightKey as String: 18,
    ]) -> AVPlayerItemVideoOutput { AVPlayerItemVideoOutput(pixelBufferAttributes: attributes) }

    /// Calls something 15 times a second until it's cancelled, and says how often that gave a frame.
    private func reading(_ name: String, _ read: @escaping @MainActor () -> Bool) -> Task<Void, Never> {
        Task {
            var count = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(66))
                if read() { count += 1 }
            }
            print("PROBE \(name) read \(count) frames")
        }
    }

    private func read(_ output: AVPlayerItemVideoOutput) -> @MainActor () -> Bool {
        {
            let time = output.itemTime(forHostTime: CACurrentMediaTime())
            return output.hasNewPixelBuffer(forItemTime: time) && output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil
        }
    }

    /// What colours the glow gets to see of an HDR video, with and without asking for ordinary ones.
    private func hdrColors() async {
        let size: [String: any Sendable] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 32,
            kCVPixelBufferHeightKey as String: 18,
        ]
        var ordinary = size
        ordinary[AVVideoColorPropertiesKey] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ]
        let outputs: [(String, AVPlayerItemVideoOutput)] = [
            ("as attributes", AVPlayerItemVideoOutput(pixelBufferAttributes: size)), ("as settings", AVPlayerItemVideoOutput(outputSettings: size)),
            ("in ordinary colours", AVPlayerItemVideoOutput(outputSettings: ordinary)),
        ]
        for (name, output) in outputs {
            let player = AVPlayer(url: file("hdr"))
            player.isMuted = true
            player.currentItem?.add(output)
            player.play()
            var colors = "nothing"
            for _ in 0..<50 where colors == "nothing" {
                try? await Task.sleep(for: .milliseconds(100))
                let time = output.itemTime(forHostTime: CACurrentMediaTime())
                guard let frame = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { continue }
                CVPixelBufferLockBaseAddress(frame, .readOnly)
                let (bytes, row) = (CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self), CVPixelBufferGetBytesPerRow(frame))
                colors = [4, 13].map { y in "\(bytes[y * row + 66]) \(bytes[y * row + 65]) \(bytes[y * row + 64])" }.joined(separator: " / ")
                CVPixelBufferUnlockBaseAddress(frame, .readOnly)
            }
            print("PROBE hdr \(name): \(colors), meant to be 255 138 84 / 38 28 92 (\(String(describing: player.currentItem?.error)))")
            player.pause()
        }
    }

    func run() async {
        await hdrColors()
        root.position = [0, 1.4, -3]
        show(screen(sunset))
        await shoot("01-bare", root, after: 6)

        // What each way of dimming does to the room.
        let effects: [(String, SurroundingsEffect)] = [
            ("02-dim-1", .dim(intensity: 1)), ("03-dim-0.3", .dim(intensity: 0.3)), ("04-semi-dark", .semiDark), ("05-dark", .dark),
            ("06-ultra-dark", .ultraDark), ("07-multiply-0.3", .colorMultiply(Color(white: 0.3))),
        ]
        for (name, effect) in effects {
            self.effect = effect
            await shoot(name, root, after: 2.5, quietly: true)
        }
        effect = nil

        // Who else can listen in without taking the picture away?
        let withCaptions = sunset
        withCaptions.currentItem?.add(AVPlayerItemLegibleOutput(mediaSubtypesForNativeRepresentation: []))
        show(screen(withCaptions))
        await shoot("11-captions-output", root)

        let late = sunset
        show(screen(late))
        try? await Task.sleep(for: .seconds(4))
        let lateOutput = smallOutput()
        late.currentItem?.add(lateOutput)
        var task = reading("12-late-output", read(lateOutput))
        await shoot("12-late-output", root)
        task.cancel()

        let plain = sunset
        let plainOutput = smallOutput(nil)
        plain.currentItem?.add(plainOutput)
        show(screen(plain))
        task = reading("13-plain-output", read(plainOutput))
        await shoot("13-plain-output", root)
        task.cancel()

        for (name, isCurved) in [("15-second-player", false), ("16-second-player-material", true)] {
            let shown = sunset
            let frames = FrameReader()
            show(isCurved ? ModelEntity(mesh: .generatePlane(width: 1.78, height: 1), materials: [VideoMaterial(avPlayer: shown)]) : screen(shown))
            task = reading(name) { frames.nextFrame(of: shown) != nil }
            await shoot(name, root)
            task.cancel()
            frames.stop()
        }

        await immersive()
        for child in Array(root.children) { child.removeFromParent() }
        player.pause()
    }

    private func immersive() async {
        do {
            let flat3D = try await PlayableAsset.make(from: file("reefdemo180"), layout: VideoLayout(eyes: .sideBySide))
            show(screen(play(flat3D)) { $0.desiredViewingMode = .stereo })
            await shoot("30-flat-3d", root)
            let reef = try await PlayableAsset.make(from: file("reefdemo180"), layout: VideoLayout(eyes: .sideBySide, shape: .dome180))
            let desert = try await PlayableAsset.make(from: file("desertde360"), layout: VideoLayout(shape: .sphere360))
            show(screen(play(reef)) { $0.desiredImmersiveViewingMode = .portal })
            await shoot("31-180-portal", root)
            show(screen(play(desert)) { $0.desiredImmersiveViewingMode = .portal })
            await shoot("32-360-portal", root)

            isFull = true
            root.position = [0, 1.6, 0]
            show(screen(play(reef)) { $0.desiredImmersiveViewingMode = .full; $0.desiredViewingMode = .stereo })
            await shoot("33-180-full", root, after: 6)
            show(screen(play(reef)) { $0.desiredImmersiveViewingMode = .full; $0.desiredViewingMode = .mono })
            await shoot("34-180-full-mono", root)
            show(screen(play(desert)) { $0.desiredImmersiveViewingMode = .full })
            await shoot("35-360-full", root)
            show(screen(play(AVURLAsset(url: try await Self.labelledFile(copying: file("desertde360"))))) { $0.desiredImmersiveViewingMode = .full })
            await shoot("37-360-file", root)

            isProgressive = true
            show(screen(play(reef)) { $0.desiredImmersiveViewingMode = .progressive })
            await shoot("40-180-progressive", root, after: 6)
            show(screen(play(desert)) { $0.desiredImmersiveViewingMode = .progressive })
            await shoot("41-360-progressive", root)
            isProgressive = false

            let ball = ModelEntity(mesh: .generateSphere(radius: 20), materials: [VideoMaterial(avPlayer: play(AVURLAsset(url: file("desertde360"))))])
            ball.scale.x = -1
            show(ball)
            await shoot("38-360-own-ball", root)
        } catch {
            print("PROBE immersive failed: \(error)")
        }
    }

    /// The same video, with its labels in the file itself.
    @concurrent
    private nonisolated static func labelledFile(copying original: URL) async throws -> URL {
        let track = try await PlayableAsset.make(from: original, layout: VideoLayout(shape: .sphere360)).loadTracks(withMediaType: .video)[0]
        let format = try await track.load(.formatDescriptions)[0]
        let target = URL.temporaryDirectory.appending(path: "\(UUID()).mov")
        let reader = try AVAssetReader(asset: AVURLAsset(url: original))
        let source = try await reader.asset.loadTracks(withMediaType: .video)[0]
        let output = AVAssetReaderTrackOutput(track: source, outputSettings: nil)
        reader.add(output)
        let writer = try AVAssetWriter(outputURL: target, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        writer.add(input)
        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        while let sample = output.copyNextSampleBuffer() {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
            var count = 0
            CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
            var timing = [CMSampleTimingInfo](repeating: .invalid, count: count)
            CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count, arrayToFill: &timing, entriesNeededOut: nil)
            var sizes = [CMSampleBufferGetTotalSampleSize(sample)]
            var relabelled: CMSampleBuffer?
            CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: CMSampleBufferGetDataBuffer(sample), formatDescription: format, sampleCount: CMSampleBufferGetNumSamples(sample),
                sampleTimingEntryCount: count, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &sizes, sampleBufferOut: &relabelled)
            if let relabelled, !input.append(relabelled) { break }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return target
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
