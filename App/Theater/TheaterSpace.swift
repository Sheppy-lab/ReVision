import RealityKit
import ReVisionCore
import SwiftUI

/// The immersive space: the surroundings on their own, or with the big screen in them.
struct TheaterSpace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var scene = TheaterScene()

    var body: some View {
        let viewing = model.preferences.viewing
        let playback = model.playback
        let arrangement = TheaterScene.Arrangement(
            viewing: viewing, layout: playback.layout, aspectRatio: Float(playback.aspectRatio),
            showsScreen: model.space == .theater && playback.item != nil)

        RealityView { content in
            content.add(scene.root)
        }
        .gesture(
            TapGesture().targetedToAnyEntity().onEnded { _ in
                // The remote can be closed like any window, so the screen has to be able to bring it back.
                if model.isRemoteOpen { playback.togglePlaying() } else { openWindow(id: SceneID.remote) }
            }
        )
        .preferredSurroundingsEffect(viewing.surroundings == .room ? .dim(intensity: Double(viewing.dimming)) : nil)
        .persistentSystemOverlays(model.space == .theater ? .hidden : .automatic)
        .onChange(of: arrangement, initial: true) { scene.arrange(arrangement, for: playback) }
        .onChange(of: model.recentering) { Task { await scene.faceViewer() } }
        .task { await scene.faceViewer() }
        .task { await scene.followPicture(of: playback) }
        .onAppear { if model.space == .closed { model.space = .backdrop } }
        .onDisappear(perform: closed)
    }

    /// Runs however the space ends, including when the viewer presses the Digital Crown.
    private func closed() {
        model.space = .closed
        if !model.isMainWindowOpen { openWindow(id: SceneID.main) }
        if model.isRemoteOpen { dismissWindow(id: SceneID.remote) }
    }
}
