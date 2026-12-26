import AVKit
import MediaAccessibility
import ReVisionCore
import SwiftUI

/// A saved video in the app's window, in visionOS's own player.
///
/// That player fills the window and hides everything else the app draws there, so ReVision's own choices
/// live inside it: the theater is among its environments, and the format has a tab under the controls.
struct PlayerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let playback = model.playback
        if let problem = playback.problem {
            ContentUnavailableView {
                Label("Can't play this video", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Back to the library") { playback.close() }
            }
        } else if model.stage.space == .theater {
            Color.clear  // the picture is on the big screen
        } else {
            SystemPlayer(model: model, skipped: playback.skipped)
                .ignoresSafeArea()
                .immersiveEnvironmentPicker {
                    Button("ReVision Theater", systemImage: "theatermasks.fill") { model.enterTheater() }
                }
        }
    }
}

/// How the picture is unpacked, for when ReVision got it wrong.
struct FormatPickers: View {
    let playback: Playback

    var body: some View {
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
}

/// ReVision's tab under the system player's controls.
private struct ViewingTab: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 24) {
            Button("Watch in the theater", systemImage: "theatermasks.fill") { model.enterTheater() }
            Spacer()
            FormatPickers(playback: model.playback)
                .pickerStyle(.menu)
                .fixedSize()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SystemPlayer: UIViewControllerRepresentable {
    let model: AppModel
    let skipped: SkipSegment?

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // Making one of these turns the headset's setting for captions from "off" to "automatic", and then some come on by themselves.
        let captionSetting = MACaptionAppearanceGetDisplayType(.user)
        let controller = AVPlayerViewController()
        MACaptionAppearanceSetDisplayType(.user, captionSetting)
        controller.player = model.playback.player
        controller.speeds = Playback.speeds.map { AVPlaybackSpeed(rate: $0, localizedName: "\($0.formatted())×") }
        controller.delegate = context.coordinator
        let tab = UIHostingController(rootView: ViewingTab(model: model))
        tab.title = "Viewing"
        tab.preferredContentSize = CGSize(width: 860, height: 100)
        controller.customInfoViewControllers = [tab]
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.contextualActions = skipped.map { segment in
            [UIAction(title: "Skipped \(segment.category.name) · Go back") { [playback = model.playback] _ in playback.watchSkipped() }]
        } ?? []
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        controller.delegate = nil  // leaving for the theater isn't going back
        controller.player = nil
    }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        private let model: AppModel

        init(model: AppModel) {
            self.model = model
        }

        /// The player's own Back button.
        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator
        ) {
            Task { if model.stage.space != .theater { model.playback.close() } }
        }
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
