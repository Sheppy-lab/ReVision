"""Temporary. Has the app say which style the theater should have and how much of the room is hidden. A video that's all around
hides 70 percent of it here instead of everything, or it couldn't be told from the full style."""
import os
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/ReVisionApp.swift", (".progressive(0.01...1, initialAmount: 1)", ".progressive(0.01...1, initialAmount: 0.7)"))
# Is it the other setting that keeps the room away on visionOS 26?
if os.environ.get("ALONE") == "true":
    edit("App/ReVisionApp.swift", ("        .immersiveEnvironmentBehavior(.coexist)  // the room may as well be Mount Hood\n", ""),
         ("if #available(visionOS 27, *) { .fromAllAround } else { .full }", ".fromAllAround"))
for path in ["App/AppModel.swift", "App/Theater/TheaterSpace.swift", "App/ReVisionApp.swift", "App/SceneActions.swift"]:
    edit(path, ("import SwiftUI\n", "import SwiftUI\nimport os\n"))
# When does the app set the style, when does visionOS hear of it, and when does the space open and close?
stage = "ReVisionCore/Sources/ReVisionCore/Stage.swift"
edit(stage, ("import Observation\n", "import Observation\nimport os\n"), ("""        style = wantedStyle
        await untilStyleIsKnown()""", """        style = wantedStyle
        Logger().notice("SCENE sets \\(String(describing: self.style), privacy: .public) to open in, known is \\(String(describing: self.knownStyle), privacy: .public)")
        await untilStyleIsKnown()"""), ("""        style = wantedStyle
        holdStyle()""", """        style = wantedStyle
        Logger().notice("SCENE sets \\(String(describing: self.style), privacy: .public)")
        holdStyle()"""))
edit("App/ReVisionApp.swift", ("model.stage.tellStyle().immersionStyle", "told(model.stage.tellStyle()).immersionStyle"), ("""struct ReVisionApp: App {
""", """struct ReVisionApp: App {
    private func told(_ style: Stage.Style) -> Stage.Style {
        Logger().notice("SCENE told \\(String(describing: style), privacy: .public)")
        return style
    }

"""))
edit("App/SceneActions.swift", ("""    func openSpace() async -> Bool { await openImmersiveSpace(id: TheaterSpace.id) == .opened }
""", """    func openSpace() async -> Bool {
        Logger().notice("SCENE asks for the space")
        let result = await openImmersiveSpace(id: TheaterSpace.id)
        Logger().notice("SCENE is open: \\(String(describing: result), privacy: .public)")
        return result == .opened
    }
"""), ("""    func closeSpace() async { await dismissImmersiveSpace() }
""", """    func closeSpace() async {
        Logger().notice("SCENE asks the space to close")
        await dismissImmersiveSpace()
        Logger().notice("SCENE has been told that it's closed")
    }
"""))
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
