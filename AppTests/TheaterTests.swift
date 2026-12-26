import AVFoundation
import RealityKit
import ReVisionCore
import SwiftUI
import Testing
import UIKit

@testable import ReVision

@Suite(.serialized)
struct TheaterTests {
    private let library: Library
    private let playback: Playback
    private let scene = TheaterScene()

    init() throws {
        library = Library(store: try LibraryStore(root: URL.temporaryDirectory.appending(path: UUID().uuidString)))
        playback = Playback(library: library, preferences: Preferences(defaults: .init()))
    }

    /// Plays a minute of red over blue, which swap places after half of it.
    private func play(_ layout: VideoLayout = VideoLayout(), turned: Bool = false, isHDR: Bool = false) async throws {
        let movie = try await TestMovie.make(
            width: 320, height: 180, seconds: 60, turned: turned, sideBySide: layout.eyes == .sideBySide, isHDR: isHDR, swapsAfter: 30)
        var item = SavedVideo(title: "Test", duration: 60, width: 320, height: 180)
        item.layout = layout
        try library.add(item, movingMediaFrom: movie, thumbnail: nil)
        playback.open(item, at: 0)
        #expect(await eventually { playback.isPlaying && playback.time > 0 })
    }

    private func arrange(
        _ viewing: ViewingSettings, layout: VideoLayout = VideoLayout(), aspectRatio: Float = 16 / 9, showsScreen: Bool = true
    ) {
        scene.arrange(.init(viewing: viewing, layout: layout, aspectRatio: aspectRatio, showsScreen: showsScreen), for: playback)
    }

    private var systemScreen: Entity? {
        scene.root.first { $0.components.has(VideoPlayerComponent.self) }
    }

    private var curvedScreen: Entity? {
        scene.root.first { $0.components[ModelComponent.self]?.materials.first is VideoMaterial }
    }

    /// What dims the room. It's all around the viewer's eyes.
    private var shade: Entity? {
        scene.root.first { $0.components[ModelSortGroupComponent.self]?.order == -1 }
    }

    @Test func aFlatScreenIsTheSystemsOwn() throws {
        arrange(ViewingSettings(curve: 0))
        let component = try #require(systemScreen?.components[VideoPlayerComponent.self])
        #expect(component.desiredImmersiveViewingMode == .portal)
        #expect(curvedScreen == nil)
    }

    @Test func aCurvedScreenIsOurOwn() throws {
        arrange(ViewingSettings(width: 6, distance: 4, curve: 1))
        let size = try #require(curvedScreen).visualBounds(relativeTo: nil).extents
        #expect(size.x < 6 && size.x > 4)  // bending it brings the sides closer together
        #expect(abs(size.y - 6 * 9 / 16) < 0.01)
        #expect(systemScreen == nil)
    }

    @Test func theCurvedScreenIsOnlyTappedWhereItIs() throws {
        arrange(ViewingSettings(width: 13, distance: 4, curve: 1))
        let screen = try #require(curvedScreen)
        let picture = try #require(screen.components[ModelComponent.self]).mesh.bounds
        let shapes = try #require(screen.components[CollisionComponent.self]).shapes.map(\.bounds)
        // Together they cover the whole bend, and the ones in the middle stay back there with it.
        let all = shapes.reduce(shapes[0]) { $0.union($1) }
        #expect(abs(all.min - picture.min).max() < 0.15 && abs(all.max - picture.max).max() < 0.15, "\(all), not \(picture)")
        #expect(shapes[7].max.z < 0.15 && shapes[8].max.z < 0.15)
    }

    @Test(arguments: [(13, 8, 8), (13, 8, 0), (13, 8, -10), (20, 4, 0), (20, 4, -20)])
    func captionsStayAboveTheRemote(width: Float, distance: Float, elevation: Float) throws {
        arrange(ViewingSettings(width: width, distance: distance, elevation: elevation, curve: 0.6))
        let caption = try #require(scene.root.first { $0.components.has(ViewAttachmentComponent.self) }).position(relativeTo: nil)
        let eyes = try #require(shade).position(relativeTo: nil)
        let degreesDown = atan2(eyes.y - caption.y, hypot(eyes.x - caption.x, eyes.z - caption.z)) * 180 / .pi
        #expect(degreesDown > 12 && degreesDown < 22, "The remote starts at 23°, not \(degreesDown)°")
    }

    @Test func anUprightVideoFitsTheSameSeat() throws {
        arrange(ViewingSettings(width: 6), aspectRatio: 9 / 16)
        #expect(abs(try #require(systemScreen).scale.y - 6 * 9 / 16) < 0.01)  // the system draws it a metre tall
    }

    @Test func threeDGetsAPictureForEachEye() throws {
        arrange(ViewingSettings(), layout: VideoLayout(eyes: .sideBySide))
        #expect(try #require(systemScreen?.components[VideoPlayerComponent.self]).desiredViewingMode == .stereo)
    }

    @Test func immersiveVideoSurroundsTheViewer() throws {
        arrange(ViewingSettings(surroundings: .stars), layout: VideoLayout(eyes: .sideBySide, shape: .dome180))
        #expect(try #require(systemScreen?.components[VideoPlayerComponent.self]).desiredImmersiveViewingMode == .progressive)
        // Wherever someone looks, there has to be something to tap, or a closed remote couldn't be brought back.
        #expect(systemScreen?.components[CollisionComponent.self]?.shapes.count == 6)
    }

    @Test func onlyARoomGetsDimmed() throws {
        let shade = try #require(self.shade)
        func percentDimmed(_ surroundings: ViewingSettings.Surroundings, layout: VideoLayout = VideoLayout(), showsScreen: Bool = true) -> Float? {
            arrange(ViewingSettings(surroundings: surroundings, dimming: 0.7), layout: layout, showsScreen: showsScreen)
            for _ in 0..<200 { scene.dim(over: 1 / 90) }
            guard shade.isEnabled else { return 0 }
            guard case .transparent(let opacity) = (shade.components[ModelComponent.self]?.materials.first as? UnlitMaterial)?.blending else { return nil }
            return (opacity.scale * 100).rounded()
        }
        #expect(percentDimmed(.room) == 70)
        #expect(percentDimmed(.stars) == 0)
        #expect(percentDimmed(.room, showsScreen: false) == 70, "behind the ordinary windows too")
        #expect(percentDimmed(.room, layout: VideoLayout(shape: .sphere360)) == 0)
    }

    /// Whoever reads the frames of a player leaves its screen empty, so the glow has to get them elsewhere.
    @Test func theScreenKeepsItsPictureWhileItGlows() async throws {
        try await play()
        arrange(ViewingSettings(glow: 1))
        // Nothing gets drawn until it's in front of someone, so this puts a small theater in a window.
        (scene.root.scale, scene.root.position) = ([0.05, 0.05, 0.05], [0, -0.065, 0.225])
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.rootViewController = UIHostingController(rootView: RealityView { [root = scene.root] content in content.add(root) })
        window.isHidden = false
        let following = Task { await scene.followPicture(of: playback) }

        let glows = await eventually {
            scene.root.first { ($0.components[ModelComponent.self]?.materials.first as? UnlitMaterial)?.color.texture != nil } != nil
        }
        #expect(glows)
        #expect(await eventually { systemScreen?.components[VideoPlayerComponent.self]?.playerScreenSize.y ?? 0 > 0 })
        following.cancel()
        window.isHidden = true
        playback.close()
    }

    @Test func theGlowGoesWhereThePictureGoes() async throws {
        try await play()
        let frames = FrameReader()
        var isRedOnTop: Bool?
        func look() {
            if let frame = frames.nextFrame(of: playback.player) { isRedOnTop = isRed(frame, x: 16, y: 0) }
        }
        #expect(await eventually { look(); return isRedOnTop == true })
        playback.seek(to: 40)
        #expect(await eventually { look(); return isRedOnTop == false })
        playback.togglePlaying()
        playback.seek(to: 10)
        #expect(await eventually { look(); return isRedOnTop == true }, "it should follow a paused video too")
        playback.close()
        #expect(frames.nextFrame(of: playback.player) == nil)
    }

    /// The glow counts on this when it uses only the left half.
    @Test func aFrameOf3DHoldsAPictureForEachEye() async throws {
        try await play(VideoLayout(eyes: .sideBySide))
        let frames = FrameReader()
        var frame: CVPixelBuffer?
        #expect(await eventually { frame = frames.nextFrame(of: playback.player); return frame != nil })
        let both = try #require(frame)
        #expect(isRed(both, x: 2, y: 9) && isRed(both, x: 13, y: 9))
        #expect(!isRed(both, x: 18, y: 9) && !isRed(both, x: 29, y: 9))
        playback.close()
    }

    /// Frames arrive the way they're stored, so the glow has to know which way up they go.
    @Test func aVideoStoredOnItsSideSaysHowToTurnIt() async throws {
        try await play(turned: true)
        #expect(playback.turns == 1)
        let frames = FrameReader()
        var frame: CVPixelBuffer?
        #expect(await eventually { frame = frames.nextFrame(of: playback.player); return frame != nil })
        let stored = try #require(frame)
        #expect(isRed(stored, x: 16, y: 1) && !isRed(stored, x: 16, y: 16))
        playback.close()
    }

    @Test func hdrGlowsAsStronglyAsItShould() async throws {
        try await play(isHDR: true)
        let frames = FrameReader()
        var frame: CVPixelBuffer?
        #expect(await eventually { frame = frames.nextFrame(of: playback.player); return frame != nil })
        let top = color(in: try #require(frame), x: 16, y: 2)
        #expect(top.red > 200 && top.green < 60 && top.blue < 60, "\(top)")
        playback.close()
    }

    private func isRed(_ frame: CVPixelBuffer, x: Int, y: Int) -> Bool {
        let pixel = color(in: frame, x: x, y: y)
        return pixel.red > pixel.blue
    }

    private func color(in frame: CVPixelBuffer, x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8) {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixel = CVPixelBufferGetBaseAddress(frame)! + y * CVPixelBufferGetBytesPerRow(frame) + x * 4
        return (pixel.load(fromByteOffset: 2, as: UInt8.self), pixel.load(fromByteOffset: 1, as: UInt8.self), pixel.load(as: UInt8.self))
    }

    @Test func theBackdropHasNoScreen() {
        arrange(ViewingSettings(surroundings: .dusk), showsScreen: false)
        #expect(systemScreen == nil && curvedScreen == nil)
        #expect(scene.root.first { $0.components.has(ModelComponent.self) && $0.isEnabledInHierarchy } != nil)
    }
}

extension Entity {
    fileprivate func first(where matches: (Entity) -> Bool) -> Entity? {
        if matches(self) { return self }
        for child in children {
            if let found = child.first(where: matches) { return found }
        }
        return nil
    }
}
