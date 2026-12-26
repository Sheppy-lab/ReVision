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
    private func play() async throws {
        let movie = try await TestMovie.make(width: 320, height: 180, seconds: 60, swapsAfter: 30)
        let item = SavedVideo(title: "Test", duration: 60, width: 320, height: 180)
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

    @Test func anUprightVideoFitsTheSameSeat() throws {
        arrange(ViewingSettings(width: 6, curve: 1), aspectRatio: 9 / 16)
        #expect(abs(try #require(systemScreen).scale.y - 6 * 9 / 16) < 0.01)  // the system draws it a metre tall
        #expect(curvedScreen == nil)
    }

    @Test func threeDStaysOnTheSystemsScreenEvenWhenCurved() throws {
        arrange(ViewingSettings(curve: 1), layout: VideoLayout(eyes: .sideBySide))
        #expect(try #require(systemScreen?.components[VideoPlayerComponent.self]).desiredViewingMode == .stereo)
        #expect(curvedScreen == nil)
    }

    @Test func immersiveVideoSurroundsTheViewer() throws {
        arrange(ViewingSettings(surroundings: .stars), layout: VideoLayout(eyes: .sideBySide, shape: .dome180))
        #expect(try #require(systemScreen?.components[VideoPlayerComponent.self]).desiredImmersiveViewingMode == .full)
        // Wherever someone looks, there has to be something to tap, or a closed remote couldn't be brought back.
        #expect(systemScreen?.components[CollisionComponent.self]?.shapes.count == 6)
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
            guard let frame = frames.nextFrame(of: playback.player) else { return }
            CVPixelBufferLockBaseAddress(frame, .readOnly)
            let pixel = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
            isRedOnTop = pixel[2] > pixel[0]  // blue, green, red
            CVPixelBufferUnlockBaseAddress(frame, .readOnly)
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
