import AVKit
import ReVisionCore
import SwiftUI

/// A saved video in the app's window, with visionOS's own controls.
struct PlayerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let playback = model.playback
        Group {
            if let problem = playback.problem {
                ContentUnavailableView("Can't play this video", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else if model.space == .theater {
                Color.clear  // the picture is on the big screen
            } else {
                SystemPlayer(player: playback.player, skipped: playback.skipped, onWatchSkipped: playback.watchSkipped)
                    .ignoresSafeArea()
            }
        }
        .ornament(attachmentAnchor: .scene(.top), contentAlignment: .bottom) {
            HStack(spacing: 12) {
                Button("Library", systemImage: "chevron.backward") { playback.close() }
                    .labelStyle(.titleAndIcon)
                LayoutMenu()
                SurroundingsMenu()
                TheaterButton()
            }
            .buttonStyle(.borderless)
            .padding(12)
            .glassBackgroundEffect()
            .padding(.bottom, 12)
        }
    }
}

/// Swaps the window for the big screen and its remote.
private struct TheaterButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Button("Theater", systemImage: "theatermasks.fill") {
            Task { await enter() }
        }
        .labelStyle(.titleAndIcon)
        .disabled(model.playback.problem != nil)
    }

    private func enter() async {
        let wasPlaying = model.playback.isPlaying
        if model.space == .closed {
            guard await openImmersiveSpace(id: SceneID.theater) == .opened else { return }
        }
        model.space = .theater
        openWindow(id: SceneID.remote)
        dismissWindow(id: SceneID.main)
        // Closing a window that's showing a video pauses it.
        if wasPlaying {
            try? await Task.sleep(for: .milliseconds(300))
            model.playback.player.play()
        }
    }
}

/// How the picture is unpacked, for when the guess from the title was wrong.
struct LayoutMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let playback = model.playback
        Menu("Format", systemImage: "view.3d") {
            Picker("Depth", selection: Binding { playback.layout.eyes } set: { playback.setLayout(VideoLayout(eyes: $0, shape: playback.layout.shape)) }) {
                Text("2D").tag(VideoLayout.Eyes.mono)
                Text("3D, side by side").tag(VideoLayout.Eyes.sideBySide)
                Text("3D, top and bottom").tag(VideoLayout.Eyes.topBottom)
            }
            Picker("Shape", selection: Binding { playback.layout.shape } set: { playback.setLayout(VideoLayout(eyes: playback.layout.eyes, shape: $0)) }) {
                Text("Screen").tag(VideoLayout.Shape.screen)
                Text("180°").tag(VideoLayout.Shape.dome180)
                Text("360°").tag(VideoLayout.Shape.sphere360)
            }
        }
        .pickerStyle(.inline)
    }
}

private struct SystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    let skipped: SkipSegment?
    let onWatchSkipped: () -> Void

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.contextualActions = skipped.map { segment in
            [UIAction(title: "Skipped \(segment.category.name) · Go back") { _ in onWatchSkipped() }]
        } ?? []
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player = nil
    }
}

extension SkipSegment.Category {
    var name: String {
        switch self {
        case .sponsor: "sponsor"
        case .selfpromo: "self-promotion"
        case .interaction: "“like and subscribe”"
        case .intro: "intro"
        case .outro: "end cards"
        }
    }
}
