"""Temporary. Has the app say which scenes come and go and how much of the room is hidden, and lets a launch argument choose
what becomes of Apple's environment when the space opens."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


app = Path("App/ReVisionApp.swift").read_text()
line = next(line for line in app.splitlines() if ".immersionStyle(selection:" in line)
edit("App/ReVisionApp.swift", (line, line + """
        .immersiveEnvironmentBehavior(ProcessInfo.processInfo.arguments.contains("coexist") ? .coexist : .automatic)"""))
for path in ["App/AppModel.swift", "App/Theater/TheaterSpace.swift"]:
    edit(path, ("import SwiftUI\n", "import SwiftUI\nimport os\n"))
edit("App/AppModel.swift", ("    private func changed(_ session: UISceneSession, isOpen: Bool) {\n", """    private func changed(_ session: UISceneSession, isOpen: Bool) {
        Logger().notice("SCENE \\(session.role.rawValue, privacy: .public) \\(isOpen ? "comes" : "goes", privacy: .public)")
"""))
edit("App/Theater/TheaterSpace.swift", ("        .persistentSystemOverlays(", """        .onImmersionChange(initial: true) { _, now in
            Logger().notice("SCENE immersion \\(now.amount.map { String(format: "%.2f", $0) } ?? "none", privacy: .public)")
        }
        .persistentSystemOverlays("""))
