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
    private let caption = Entity()
    private var sky: Entity?

    private var arrangement: Arrangement?
    private var eyes = SIMD3<Float>(0, 1.3, 0)
    private var heading: Float = 0

    private let session = ARKitSession()
    private let tracking = WorldTrackingProvider()

    private var glowField = GlowField()
    private var glowTexture: TextureResource?
    private var pictureOutput: (item: AVPlayerItem, output: AVPlayerItemVideoOutput)?

    init() {
        root.addChild(mount)
        mount.addChild(glow)
        mount.addChild(caption)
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

        mount.isEnabled = new.showsScreen
        sky?.isEnabled = !(new.showsScreen && new.layout.shape != .screen)
        guard new.showsScreen else {
            removeScreen()
            return
        }

        // Bending an upright picture gains nothing, and the system knows how to turn the ones phones store sideways.
        let isCurved = new.layout == VideoLayout() && new.aspectRatio > 1 && new.viewing.curveRadius != nil
        let wanted: Surface = isCurved ? .curved : .system(new.layout)
        if wanted != surface {
            removeScreen()
            surface = wanted
            screen = wanted == .curved ? curvedScreen(for: playback.player) : systemScreen(for: playback.player, layout: new.layout)
            screen.components.set(InputTargetComponent())
            mount.addChild(screen)
            caption.components.set(ViewAttachmentComponent(rootView: CaptionView(playback: playback)))
        }
        layOut()
        place()
    }

    private func removeScreen() {
        screen.removeFromParent()
        screen = Entity()
        surface = nil
    }

    private func systemScreen(for player: AVPlayer, layout: VideoLayout) -> Entity {
        var component = VideoPlayerComponent(avPlayer: player)
        // Only matters to videos with a picture for each eye. Spatial ones have that without `layout` saying so.
        component.desiredViewingMode = .stereo
        component.desiredImmersiveViewingMode = layout.shape == .screen ? .portal : .full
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
            let data = ScreenGeometry.screen(width: width, height: height, radius: radius, cornerRadius: width * 0.012)
            guard let mesh = try? MeshResource.make(from: data) else { return }
            screen.components[ModelComponent.self]?.mesh = mesh
            let bounds = mesh.bounds
            let box = ShapeResource.generateBox(size: max(bounds.extents, SIMD3(repeating: 0.01))).offsetBy(translation: bounds.center)
            screen.components.set(CollisionComponent(shapes: [box]))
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

        caption.isEnabled = surface == .curved
        caption.position = [0, -height * 0.4, 0.15]
        // Text keeps the same apparent size however far away the screen is.
        caption.scale = SIMD3(repeating: viewing.distance / 1.3)
    }

    private func place() {
        guard let arrangement else { return }
        sky?.position = eyes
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

    // MARK: Following the viewer

    /// Finds out where the viewer is and which way they face, and brings the screen there.
    func faceViewer() async {
        if tracking.state != .running {
            try? await session.run([tracking])
        }
        for _ in 0..<40 where !Task.isCancelled {
            if let device = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()), device.isTracked {
                let (_, up, backward, position) = device.originFromAnchorTransform.columns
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
        var last = CACurrentMediaTime()
        var drawnSize = SIMD2<Float>.zero
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(66))
            // The system only knows its screen's real size once the first frame arrives.
            if let size = screen.components[VideoPlayerComponent.self]?.playerScreenSize, size != drawnSize {
                drawnSize = size
                layOut()
            }
            guard glow.isEnabled, mount.isEnabled, let frame = nextFrame(of: playback.player) else { continue }
            let now = CACurrentMediaTime()
            drawGlow(from: frame, elapsed: now - last)
            last = now
        }
    }

    /// A tiny copy of the current frame. Asking for it this small lets the video hardware do the averaging.
    private func nextFrame(of player: AVPlayer) -> CVPixelBuffer? {
        guard let item = player.currentItem else { return nil }
        if pictureOutput?.item !== item {
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 32,
                kCVPixelBufferHeightKey as String: 18,
            ])
            item.add(output)
            pictureOutput = (item, output)
        }
        guard let output = pictureOutput?.output else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    private func drawGlow(from frame: CVPixelBuffer, elapsed: Double) {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(frame) else { return }
        let (rowLength, height) = (CVPixelBufferGetBytesPerRow(frame), CVPixelBufferGetHeight(frame))
        let pixels = glowField.update(
            frame: UnsafeRawBufferPointer(start: start, count: rowLength * height), width: CVPixelBufferGetWidth(frame),
            height: height, bytesPerRow: rowLength, elapsed: elapsed)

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
