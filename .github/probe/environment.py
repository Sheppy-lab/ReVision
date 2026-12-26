"""Temporary. Has the app say which style the theater should have and how much of the room is hidden. A video that's all around
hides 70 percent of it here instead of everything, or it couldn't be told from the full style."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/ReVisionApp.swift", (".progressive(0.01...1, initialAmount: 1)", ".progressive(0.01...1, initialAmount: 0.7)"))
for path in ["App/AppModel.swift", "App/Theater/TheaterSpace.swift"]:
    edit(path, ("import SwiftUI\n", "import SwiftUI\nimport os\n"))
edit("App/AppModel.swift", ("        stage.askForTheater(whilePlaying: playback.isPlaying)\n", """        stage.askForTheater(whilePlaying: playback.isPlaying)
        Logger().notice("SCENE \\(self.playback.item?.title ?? "?", privacy: .public) wants \\(String(describing: self.stage.wantedStyle), privacy: .public)")
"""))
edit("App/Theater/TheaterSpace.swift", ("        .onChange(of: stage.wantedStyle) { stage.updateStyle() }\n", """        .onChange(of: stage.wantedStyle) {
            Logger().notice("SCENE now wants \\(String(describing: stage.wantedStyle), privacy: .public)")
            stage.updateStyle()
        }
        .onImmersionChange(initial: true) { _, now in
            Logger().notice("SCENE immersion \\(now.amount.map { String(format: "%.2f", $0) } ?? "none", privacy: .public)")
        }
"""))
