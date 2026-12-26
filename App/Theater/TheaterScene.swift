import ARKit
import AVFoundation
import RealityKit
import ReVisionCore
import SwiftUI

/// The entities in the theater: a screen that always faces the viewer, the glow around it, and the sky.
final class TheaterScene {
    struct Arrangement: Equatable {
        var viewing: ViewingSettings
        var layout: VideoLayout
        /// Width over height of the picture.
        var aspectRatio: Float
        var showsScreen: Bool
    }

    /// The two ways to draw the picture.
    private enum Surface: Equatable {
        /// The system's own screen. It does 3D, 180°, 360°, HDR and captions, but only flat.
        case system(VideoLayout)
        /// Our own bent mesh, for ordinary video.
        case curved
    }

    let root = Entity()

    /// Everything that sits in front of the viewer. Its +Z points back at them.
    private let mount = Entity()
    private var screen = Entity()
    private var surface: Surface?
    private let glow = ModelEntity()
    /// Captions for the curved screen. The system's draws its own.
    private let caption = Entity()
    private var sky: Entity?
    private let shade = Sky.shade()
    /// How much of the room's light the shade takes away now, and how much it should.
    private var dimming: (now: Float, wanted: Float) = (0, 0)

    private var arrangement: Arrangement?
    private var eyes = SIMD3<Float>(0, 1.3, 0)
    private var heading: Float = 0

    private let session = ARKitSession()
    private let tracking = WorldTrackingProvider()

    private let frames = FrameReader()
    private var glowField = GlowField()
    private var glowTexture: TextureResource?

    init() {
        root.addChild(mount)
        glow.components.set(ModelSortGroupComponent(group: Sky.light, order: 1))
        mount.addChild(glow)
        mount.addChild(caption)
        shade.isEnabled = false
        root.addChild(shade)
    }

    // MARK: Arranging

    func arrange(_ new: Arrangement, for playback: Playback) {
        let old = arrangement
        arrangement = new
        if new.viewing.surroundings != old?.viewing.surroundings {
            sky?.removeFromParent()
            sky = Sky.entity(for: new.viewing.surroundings)
            if let sky { root.addChild(sky) }
        }

        let isVideoAllAround = new.showsScreen && new.layout.shape != .screen
        mount.isEnabled = new.showsScreen
        sky?.isEnabled = !isVideoAllAround
        dimming.wanted = new.viewing.surroundings == .room && !isVideoAllAround ? new.viewing.dimming : 0
        guard new.showsScreen else {
            removeScreen()
            return
        }

        let wanted: Surface = new.viewing.curveRadius == nil ? .system(new.layout) : .curved
        if wanted != surface {
            removeScreen()
            surface = wanted
            if wanted == .curved {
                screen = curvedScreen(for: playback.player)
                caption.components.set(ViewAttachmentComponent(rootView: CaptionView(playback: playback)))
            } else {
                screen = systemScreen(for: playback.player, layout: new.layout)
            }
            screen.components.set(InputTargetComponent())
            mount.addChild(screen)
        }
        layOut()
        place()
    }

    private func removeScreen() {
        screen.removeFromParent()
        screen = Entity()
        caption.components.remove(ViewAttachmentComponent.self)
        surface = nil
    }

    private func systemScreen(for player: AVPlayer, layout: VideoLayout) -> Entity {
        var component = VideoPlayerComponent(avPlayer: player)
        // Only matters to videos with a picture for each eye. Spatial ones have that without `layout` saying so.
        component.desiredViewingMode = .stereo
        component.desiredImmersiveViewingMode = layout.shape == .screen ? .portal : .progressive
        let entity = Entity()
        entity.components.set(component)
        return entity
    }

    private func curvedScreen(for player: AVPlayer) -> Entity {
        // Its shape comes later, from `layOut`.
        ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [VideoMaterial(avPlayer: player)])
    }

    /// Something to tap when the picture is all around: six walls, because a look from inside a ball never meets it.
    private static let surroundings: [ShapeResource] = {
        let directions: [SIMD3<Float>] = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]
        return directions.map { direction in
            let size = SIMD3<Float>(repeating: 10) - abs(direction) * 9.9
            return ShapeResource.generateBox(size: size).offsetBy(translation: direction * 5)
        }
    }()

    /// Sizes the screen, the glow and the caption.
    private func layOut() {
        guard let arrangement, let surface else { return }
        let viewing = arrangement.viewing
        // The width is that of a 16:9 screen. Narrower pictures get its height, or upright ones would tower.
        let height = viewing.width / max(arrangement.aspectRatio, 16 / 9)
        let width = height * arrangement.aspectRatio
        let radius = surface == .curved ? viewing.curveRadius : nil

        switch surface {
        case .system(let layout) where layout.shape == .screen:
            // The system draws its screen one metre tall.
            let drawnHeight = screen.components[VideoPlayerComponent.self]?.playerScreenSize.y ?? 0
            screen.scale = SIMD3(repeating: height / (drawnHeight > 0 ? drawnHeight : 1))
            screen.components.set(CollisionComponent(shapes: [.generateBox(width: arrangement.aspectRatio, height: 1, depth: 0.01)]))
        case .system:
            screen.scale = .one
            screen.components.set(CollisionComponent(shapes: Self.surroundings))
        case .curved:
            guard let radius else { return }
            let data = ScreenGeometry.screen(width: width, height: height, radius: radius, cornerRadius: width * 0.012)
            guard let mesh = try? MeshResource.make(from: data) else { return }
            screen.components[ModelComponent.self]?.mesh = mesh
            // One box around the whole bend would reach out to the viewer, past the remote.
            let strips = ScreenGeometry.strips(width: width, radius: radius).map { strip in
                ShapeResource.generateBox(width: strip.width, height: height, depth: 0.01)
                    .offsetBy(rotation: simd_quatf(angle: strip.turn, axis: [0, 1, 0]), translation: strip.middle)
            }
            screen.components.set(CollisionComponent(shapes: strips))
        }

        // The glow hangs a hand's width behind the picture, bent the same way.
        let reach = GlowField.reach
        let gap: Float = 0.12
        let glowData = ScreenGeometry.screen(width: width * reach.x, height: height * reach.y, radius: radius.map { $0 + gap })
        glow.position.z = -gap
        glow.isEnabled = viewing.glow > 0 && arrangement.layout.shape == .screen
        if glow.isEnabled, let mesh = try? MeshResource.make(from: glowData) {
            glow.components.set(ModelComponent(mesh: mesh, materials: [glowMaterial()]))
        }

        // Text keeps the same apparent size however far away the screen is. A long line needs more room in front of it
        // then, or the sides of the bend would cover its ends.
        caption.scale = SIMD3(repeating: viewing.distance / 1.3)
        caption.position.z = 0.15 + viewing.distance * 0.035
        // The remote starts 23° below eye level. A tall screen up close reaches down behind it, and so does a lowered one, but
        // nobody could read the text there.
        let lowest = (viewing.distance - caption.position.z) * tan((21 + min(viewing.elevation, 0)) * .pi / 180)
        caption.position.y = -min(height * 0.4, lowest)
    }

    private func place() {
        guard let arrangement else { return }
        sky?.position = eyes
        shade.position = eyes
        guard arrangement.layout.shape == .screen else {
            // Immersive video surrounds the viewer instead of standing in front of them.
            mount.transform = Transform(rotation: simd_quatf(angle: heading, axis: [0, 1, 0]), translation: eyes)
            return
        }
        let viewing = arrangement.viewing
        let (position, rotation) = ScreenGeometry.placement(
            eyes: eyes, heading: heading, distance: viewing.distance, elevation: viewing.elevation)
        mount.transform = Transform(rotation: simd_quatf(vector: rotation), translation: position)
    }

    /// Turns the room's lights down or up like a cinema's, a little with every frame.
    func dim(over seconds: TimeInterval) {
        guard dimming.now != dimming.wanted else { return }
        let rest = (dimming.wanted - dimming.now) * exp(-4 * Float(seconds))
        dimming.now = abs(rest) < 0.004 ? dimming.wanted : dimming.wanted - rest
        shade.isEnabled = dimming.now > 0
        shade.model?.materials = [Sky.shade(dimming: dimming.now)]
    }

    // MARK: Following the viewer

    /// Finds out where the viewer is and which way they face, and brings the screen there.
    func faceViewer() async {
        if tracking.state != .running {
            try? await session.run([tracking])
        }
        for _ in 0..<60 where !Task.isCancelled {
            // Until it knows better, ARKit may have the viewer right at the origin, which is on the floor.
            if let viewer = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()), viewer.isTracked,
                !simd_almost_equal_elements(viewer.originFromAnchorTransform, matrix_identity_float4x4, 0.05) {
                let (_, up, backward, position) = viewer.originFromAnchorTransform.columns
                eyes = [position.x, position.y, position.z]
                heading = ScreenGeometry.heading(looking: -[backward.x, backward.y, backward.z], up: [up.x, up.y, up.z])
                place()
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Following the picture

    /// Keeps the glow in step with the picture, until the space closes.
    func followPicture(of playback: Playback) async {
        defer { frames.stop() }
        var last = CACurrentMediaTime()
        var drawnSize = SIMD2<Float>.zero
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(66))
            // The system only knows its screen's real size once the first frame arrives.
            if let size = screen.components[VideoPlayerComponent.self]?.playerScreenSize, size != drawnSize {
                drawnSize = size
                layOut()
            }
            guard glow.isEnabledInHierarchy else {
                frames.stop()
                continue
            }
            guard let frame = frames.nextFrame(of: playback.player) else { continue }
            let now = CACurrentMediaTime()
            drawGlow(from: frame, turns: playback.turns, elapsed: now - last)
            last = now
        }
    }

    private func drawGlow(from frame: CVPixelBuffer, turns: Int, elapsed: Double) {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(frame) else { return }
        // A 3D video's frame holds a picture for each eye, and one of them is enough.
        let eyes = arrangement?.layout.eyes
        let width = CVPixelBufferGetWidth(frame) / (eyes == .sideBySide ? 2 : 1)
        let height = CVPixelBufferGetHeight(frame) / (eyes == .topBottom ? 2 : 1)
        let rowLength = CVPixelBufferGetBytesPerRow(frame)
        let pixels = glowField.update(
            frame: UnsafeRawBufferPointer(start: start, count: rowLength * height), width: width, height: height,
            bytesPerRow: rowLength, turns: turns, elapsed: elapsed)

        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
            let image = CGImage(
                width: GlowField.columns, height: GlowField.rows, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: GlowField.columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                shouldInterpolate: true, intent: .defaultIntent)
        else { return }
        if let glowTexture {
            try? glowTexture.replace(withImage: image, options: .init(semantic: .color))
        } else {
            glowTexture = try? TextureResource(image: image, options: .init(semantic: .color))
            glow.model?.materials = [glowMaterial()]
        }
    }

    private func glowMaterial() -> any RealityKit.Material {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        let strength = arrangement?.viewing.glow ?? 0
        material.color = .init(tint: .white, texture: glowTexture.map { .init($0) })
        material.blending = .transparent(opacity: .init(floatLiteral: glowTexture == nil ? 0 : strength))
        material.writesDepth = false  // light doesn't hide what's behind it
        return material
    }
}

/// Captions for the curved screen.
private struct CaptionView: View {
    let playback: Playback

    var body: some View {
        if let caption = playback.caption {
            Text(caption)
                .font(.system(size: 34, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.black.opacity(0.7), in: .rect(cornerRadius: 12))
                .frame(maxWidth: 900)
        }
    }
}

extension MeshResource {
    static func make(from data: MeshData) throws -> MeshResource {
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffers.Positions(data.positions)
        descriptor.normals = MeshBuffers.Normals(data.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(data.textureCoordinates)
        descriptor.primitives = .triangles(data.triangles)
        return try generate(from: [descriptor])
    }
}
