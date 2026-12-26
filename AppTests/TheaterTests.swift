import AVFoundation
import RealityKit
import ReVisionCore
import Testing

@testable import ReVision

struct TheaterTests {
    private let playback: Playback
    private let scene = TheaterScene()

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        playback = Playback(library: Library(store: try LibraryStore(root: folder)), preferences: Preferences(defaults: .init()))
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
