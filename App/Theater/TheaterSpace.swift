import RealityKit
import ReVisionCore
import SwiftUI

/// The immersive space: the surroundings on their own, or with the big screen in them.
struct TheaterSpace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var scene = TheaterScene()
    @State private var headphones = HeadphoneControls()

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
        }
        .gesture(
            TapGesture().targetedToAnyEntity().onEnded { _ in
                // The remote can be closed like any window, so the screen has to be able to bring it back.
                if model.isRemoteOpen { playback.togglePlaying() } else { openWindow(id: SceneID.remote) }
            }
        )
        .preferredSurroundingsEffect(surroundingsEffect)
        .persistentSystemOverlays(model.space == .theater ? .hidden : .automatic)
        .onChange(of: arrangement, initial: true) { scene.arrange(arrangement, for: playback) }
        .onChange(of: model.recentering) { Task { await scene.faceViewer() } }
        .onWorldRecenter { Task { await scene.faceViewer() } }  // someone held the Digital Crown
        .onChange(of: nowPlaying, initial: true) { _, now in
            guard now.isInTheater else { return headphones.turnOff() }
            headphones.turnOn(for: playback)
            headphones.update(from: playback, thumbnail: playback.item.map(model.library.thumbnailURL))
        }
        .task { await scene.faceViewer() }
        .task { await scene.followPicture(of: playback) }
        .onAppear { if model.space == .closed { model.space = .backdrop } }
        .onDisappear(perform: closed)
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

    private var surroundingsEffect: SurroundingsEffect {
        let viewing = model.preferences.viewing
        let dimming = viewing.surroundings == .room && !model.isVideoAllAround ? viewing.dimming : 0
        // Multiplying by white changes nothing. Where there's no room to dim, the system has to be told so, or it
        // darkens the picture.
        return .colorMultiply(Color(white: Double(1 - dimming)))
    }

    private var nowPlaying: NowPlaying {
        let playback = model.playback
        return NowPlaying(
            isInTheater: model.space == .theater, item: playback.item?.id, isPlaying: playback.isPlaying, speed: playback.speed,
            duration: playback.duration, jumps: playback.jumps)
    }

    /// Runs however the space ends, including when the viewer presses the Digital Crown.
    private func closed() {
        headphones.turnOff()
        model.space = .closed
        if !model.isMainWindowOpen { openWindow(id: SceneID.main) }
        if model.isRemoteOpen { dismissWindow(id: SceneID.remote) }
    }
}
