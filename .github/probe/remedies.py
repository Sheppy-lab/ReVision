"""Temporary, after environment.py. Ways to declare the theater's space, picked by WAY when the app starts:

asis: as ReVision does. only: no other style is allowed at the moment. spaces: videos that are all around have a space of their own.
full: those have the full style instead, and the video too. again: when the space turns out wrong, it's closed and opened once more.
fresh: every visit has a space of its own, told apart by a value. destroy: visionOS is told to forget a space once it has closed.
"""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/ReVisionApp.swift", ("extension Stage.Style {\n", """enum Way {
    static let now = ProcessInfo.processInfo.environment["WAY"] ?? "asis"
    static var amount: Double?
    static var isOpeningAgain = false
}

extension Stage.Style {
"""), ("        .immersiveEnvironmentBehavior(.coexist)  // the room may as well be Mount Hood\n", """        .immersiveEnvironmentBehavior(.coexist)  // the room may as well be Mount Hood

        ImmersiveSpace(id: "only") {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(model.stage.tellStyle().immersionStyle), in: model.stage.tellStyle().immersionStyle)
        .immersiveEnvironmentBehavior(.coexist)

        ImmersiveSpace(id: "fresh", for: UUID.self) { _ in
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(model.stage.tellStyle().immersionStyle), in: .mixed, .full, .fromAllAround)
        .immersiveEnvironmentBehavior(.coexist)

        ImmersiveSpace(id: "ordinary") {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant((model.stage.tellStyle() == .full ? Stage.Style.full : .mixed).immersionStyle), in: .mixed, .full)
        .immersiveEnvironmentBehavior(.coexist)

        ImmersiveSpace(id: "around") {
            TheaterSpace()
                .environment(model)
        }
        .immersionStyle(selection: .constant(.fromAllAround), in: .fromAllAround)
"""), ("        case .progressive: .fromAllAround\n", """        case .progressive: if Way.now == "full" { .full } else { .fromAllAround }
"""))
edit("App/Theater/TheaterScene.swift", ("layout.shape == .screen ? .portal : .progressive", 'layout.shape == .screen ? .portal : Way.now == "full" ? .full : .progressive'))
edit("App/Theater/TheaterSpace.swift", ("        .onImmersionChange(initial: true) { _, now in\n", """        .onImmersionChange(initial: true) { _, now in
            Way.amount = now.amount
"""))
edit("App/AppModel.swift", ("    private func changed(_ session: UISceneSession, isOpen: Bool) {\n", """    private func changed(_ session: UISceneSession, isOpen: Bool) {
        let isSpace = session.role.rawValue == "UISceneSessionRoleImmersiveSpaceApplication"
        if isSpace { Logger().notice("SCENE WAY the space \\(session.persistentIdentifier, privacy: .public) \\(isOpen ? "opens" : "closes", privacy: .public)") }
        if Way.isOpeningAgain, isSpace { return }
        if Way.now == "destroy", isSpace, !isOpen {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { @Sendable error in
                Logger().notice("SCENE WAY can't forget it: \\(String(describing: error), privacy: .public)")
            }
        }
"""))
edit("App/SceneActions.swift", ('SCENE asks for the space")', 'SCENE asks for the space, way \\(Way.now, privacy: .public)")'), ("""        let result = await openImmersiveSpace(id: TheaterSpace.id)
""", """        let wanted = Stage.last
        let id = switch Way.now {
        case "only": "only"
        case "spaces": wanted == .progressive ? "around" : "ordinary"
        default: TheaterSpace.id
        }
        let result = Way.now == "fresh" ? await openImmersiveSpace(id: "fresh", value: UUID()) : await openImmersiveSpace(id: id)
        if Way.now == "again", result == .opened {
            for attempt in 1...3 {
                try? await Task.sleep(for: .seconds(2.5))
                let right = switch wanted {
                case .mixed: Way.amount == 0
                case .full: Way.amount == 1
                case .progressive: (Way.amount ?? 0) > 0
                }
                Logger().notice("SCENE WAY attempt \\(attempt) gave \\(Way.amount ?? -1, privacy: .public), which is \\(right ? "right" : "wrong", privacy: .public)")
                if right { break }
                Way.isOpeningAgain = true
                await dismissImmersiveSpace()
                try? await Task.sleep(for: .seconds(0.5))
                let again = await openImmersiveSpace(id: id)
                Way.isOpeningAgain = false
                Logger().notice("SCENE WAY opened again: \\(String(describing: again), privacy: .public)")
            }
        }
"""))
# What the space was last asked to open in.
edit("ReVisionCore/Sources/ReVisionCore/Stage.swift", ("    public private(set) var space = Space.closed\n", "    public static var last = Style.mixed\n    public private(set) var space = Space.closed\n"),
     ('        Logger().notice("SCENE sets \\(String(describing: self.style), privacy: .public) to open in', '        Self.last = style\n        Logger().notice("SCENE sets \\(String(describing: self.style), privacy: .public) to open in'))
edit("UITests/TourTests.swift", ("        app.launch()\n", '        app.launchEnvironment["WAY"] = ProcessInfo.processInfo.environment["WAY"] ?? ""\n        app.launch()\n'))
