"""Temporary. Has the app say what becomes of a tap on the player's Back button, and lets it do without either part of how captions
go by the headset's setting."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/Player/PlayerView.swift", ("import SwiftUI\n", "import SwiftUI\nimport os\n"),
     ("        MACaptionAppearanceSetDisplayType(.user, captionSetting)\n", """        if !Playback.variant.contains("nosetting") { MACaptionAppearanceSetDisplayType(.user, captionSetting) }
        Logger().notice("BACK a player is made, captions were \\(captionSetting.rawValue, privacy: .public)")
"""),
     ("        controller.delegate = nil  // leaving", """        Logger().notice("BACK a player is taken apart")
        controller.delegate = nil  // leaving"""),
     ("            Task { if model.stage.space != .theater { model.playback.close() } }\n", """            Logger().notice("BACK the player asks to end, and the space is \\(String(describing: self.model.stage.space), privacy: .public)")
            Task { if model.stage.space != .theater { model.playback.close() } }
        }

        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            willBeginFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator
        ) {
            Logger().notice("BACK the player fills the window")
"""))
edit("App/Player/Playback.swift", ("import UIKit\n", "import UIKit\nimport os\n"), ("    init(library: Library, preferences: Preferences) {\n", """    static let variant = ProcessInfo.processInfo.environment["VARIANT"] ?? ""

    init(library: Library, preferences: Preferences) {
        if Self.variant.contains("noauto") { player.appliesMediaSelectionCriteriaAutomatically = false }
        Logger().notice("BACK variant \\(Self.variant, privacy: .public)")
"""), ("""    func close() {
        saveProgress()
""", """    func close() {
        Logger().notice("BACK the video is closed")
        saveProgress()
"""))
edit("UITests/TourTests.swift", ("        app.launch()\n", '        app.launchEnvironment["VARIANT"] = ProcessInfo.processInfo.environment["VARIANT"] ?? ""\n        app.launch()\n'))
