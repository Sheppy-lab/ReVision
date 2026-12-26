import RealityKit
import ReVisionCore
import SwiftUI

/// The immersive space: the surroundings on their own, or with the big screen in them.
struct TheaterSpace: View {
    /// Videos that are all around have a space of their own.
    static func id(for style: Stage.Style) -> String { style == .progressive ? "all around" : "theater" }

    /// This stands in between because a view that's given nothing isn't made again when a viewing option changes.
    /// Otherwise every step of a slider would build another theater, only to throw it away.
    var body: some View { Theater() }
}

private struct Theater: View {
    @Environment(AppModel.self) private var model
    private var actions = SceneActions()
    @State private var scene = TheaterScene()
    @State private var lights: EventSubscription?

    /// What Control Center shows. Its clock runs by itself, so a jump is worth telling but a tick isn't.
    private struct NowPlaying: Equatable {
        var isInTheater: Bool
        var item: SavedVideo.ID?
        var isPlaying: Bool
        var speed: Float
        var duration: Double
        var jumps: Int
    }

    var body: some View {
        let playback = model.playback
        let stage = model.stage
        let arrangement = self.arrangement

        RealityView { content in
            content.add(scene.root)
            lights = content.subscribe(to: SceneEvents.Update.self) { [scene] frame in scene.dim(over: frame.deltaTime) }
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { _ in tapScreen() })
        .persistentSystemOverlays(stage.space == .theater ? .hidden : .automatic)
        .onChange(of: arrangement, initial: true) { scene.arrange(arrangement, for: playback) }
        .onChange(of: model.recentering) { Task { await scene.faceViewer() } }
        .onWorldRecenter { Task { await scene.faceViewer() } }  // someone held the Digital Crown
        .onChange(of: nowPlaying, initial: true) { _, now in
            guard now.isInTheater else { return }
            model.headphones.turnOn(for: playback)
            model.headphones.update(from: playback, thumbnail: playback.item.map(model.library.thumbnailURL))
        }
        .onChange(of: stage.wantedStyle) { stage.updateStyle() }
        // Both can happen while the space is still opening, before there's anyone to see it change.
        .onChange(of: stage.isLeaving, initial: true) {
            if stage.isLeaving { Task { await stage.leaveTheater(with: actions) } }
        }
        .onChange(of: stage.hasWindows, initial: true) { Task { await stage.closeDesertedBackdrop(with: actions) } }
        .task { await scene.faceViewer() }
        .task { await scene.followPicture(of: playback) }
    }

    private var arrangement: TheaterScene.Arrangement {
        let playback = model.playback
        var viewing = model.preferences.viewing
        if !playback.canGlow { viewing.glow = 0 }
        if !playback.canCurve { viewing.curve = 0 }
        return TheaterScene.Arrangement(
            viewing: viewing, layout: playback.layout, aspectRatio: Float(playback.aspectRatio),
            showsScreen: model.stage.space == .theater && playback.item != nil && !model.stage.needsOtherSpace)
    }

    private var nowPlaying: NowPlaying {
        let playback = model.playback
        return NowPlaying(
            isInTheater: model.stage.space == .theater, item: playback.item?.id, isPlaying: playback.isPlaying, speed: playback.speed,
            duration: playback.duration, jumps: playback.jumps)
    }

    /// Plays or pauses. The remote can be closed like any window, though, so the screen has to be able to bring it back.
    private func tapScreen() {
        if model.stage.hasRemote {
            model.playback.togglePlaying()
        } else {
            Task { await model.stage.openRemote(with: actions) }
        }
    }
}
