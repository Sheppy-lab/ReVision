import RealityKit
import ReVisionCore
import SwiftUI

/// The immersive space: the surroundings on their own, or with the big screen in them.
struct TheaterSpace: View {
    /// This stands in between because a view that's given nothing isn't made again when a viewing option changes.
    /// Otherwise every step of a slider would build another theater, only to throw it away.
    var body: some View { Theater() }
}

private struct Theater: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var scene = TheaterScene()
    @State private var lights: EventSubscription?
    @State private var isRemoteComing = false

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
        let arrangement = self.arrangement

        RealityView { content in
            content.add(scene.root)
            lights = content.subscribe(to: SceneEvents.Update.self) { [scene] frame in scene.dim(over: frame.deltaTime) }
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { _ in tapScreen() })
        .persistentSystemOverlays(model.space == .theater ? .hidden : .automatic)
        .onChange(of: arrangement, initial: true) { scene.arrange(arrangement, for: playback) }
        .onChange(of: model.recentering) { Task { await scene.faceViewer() } }
        .onWorldRecenter { Task { await scene.faceViewer() } }  // someone held the Digital Crown
        .onChange(of: nowPlaying, initial: true) { _, now in
            guard now.isInTheater else { return }
            model.headphones.turnOn(for: playback)
            model.headphones.update(from: playback, thumbnail: playback.item.map(model.library.thumbnailURL))
        }
        .onChange(of: model.isLeaving) { _, isLeaving in
            if isLeaving { Task { await leave() } }
        }
        .onChange(of: model.windows.isEmpty) { _, isEmpty in
            // A backdrop with nothing in front of it would leave the viewer stranded.
            if isEmpty, model.space == .backdrop { Task { await dismissImmersiveSpace() } }
        }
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
            showsScreen: model.space == .theater && playback.item != nil)
    }

    private var nowPlaying: NowPlaying {
        let playback = model.playback
        return NowPlaying(
            isInTheater: model.space == .theater, item: playback.item?.id, isPlaying: playback.isPlaying, speed: playback.speed,
            duration: playback.duration, jumps: playback.jumps)
    }

    /// Plays or pauses. The remote can be closed like any window, though, so the screen has to be able to bring it back.
    private func tapScreen() {
        guard model.windows.isEmpty else { return model.playback.togglePlaying() }
        guard !isRemoteComing else { return }  // it takes a moment, and people tap again
        isRemoteComing = true
        openWindow(id: SceneID.remote)
        Task {
            await wait { !model.windows.isEmpty }
            isRemoteComing = false
        }
    }

    /// Trades the big screen and its remote for the ordinary window.
    private func leave() async {
        // The system puts a new window right in front of one that's already open, and the remote sits low. With the remote
        // gone, the window comes to where the viewer is looking.
        dismissWindow(id: SceneID.remote)
        await wait { model.windows.isEmpty }
        openWindow(id: SceneID.main)
        await wait { !model.windows.isEmpty }
        await dismissImmersiveSpace()
    }

    /// Gives a window a few seconds to come or go.
    private func wait(until isDone: () -> Bool) async {
        for _ in 0..<100 where !isDone() { try? await Task.sleep(for: .milliseconds(50)) }
    }
}
