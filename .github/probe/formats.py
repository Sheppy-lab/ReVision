"""Temporary, after environment.py and captions.py. Changes the format back and forth in the theater, and says whether the room comes
back. visionOS loses a change that comes too soon after a video was all around, so this tries how long to wait."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("ReVisionCore/Sources/ReVisionCore/Stage.swift",
     ("    public private(set) var space = Space.closed\n", "    public static var hold = 2.0\n    public private(set) var space = Space.closed\n"),
     ("        let seconds = style == .progressive ? 5 : 2  // for longer, or visionOS loses the way back to the room\n", "        let seconds = style == .progressive ? Self.hold : 2.0\n"))
edit("App/Theater/TheaterSpace.swift", ("        .onImmersionChange(initial: true) { _, now in\n", """        .onImmersionChange(initial: true) { _, now in
            AppModel.amount = now.amount ?? -1
"""))
edit("App/AppModel.swift", ("""        Task { await watchCaptions() }
""", """        Task { await watchCaptions() }
        if ProcessInfo.processInfo.environment["FORMATS"] != nil { Task { await tourFormats() } }
"""), ("""    private func watchCaptions() async {
""", """    static var amount = -1.0

    private func tourFormats() async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func until(_ condition: () -> Bool) async {
            for _ in 0..<1200 where !condition() { await wait(0.1) }
        }
        func say(_ what: String) { Logger().notice("SCENE FORMATS \\(what, privacy: .public)") }
        func theater() async {
            enterTheater()
            await until { stage.space == .theater && stage.hasRemote }
            await wait(12)
        }
        func window() async {
            stage.askToLeave()
            await until { stage.space == .closed && !stage.hasRemote }
            await wait(8)
        }
        await until { library.items.contains { $0.title.hasPrefix("Sunset") } }
        await wait(8)
        guard let item = library.items.first(where: { $0.title.hasPrefix("Sunset") }) else { return say("no video") }
        let holds = (ProcessInfo.processInfo.environment["HOLDS"] ?? "").split(separator: " ").compactMap { Double($0) }
        for surroundings in [ViewingSettings.Surroundings.room, .void] {
            preferences.viewing.surroundings = surroundings
            let right = surroundings == .room ? 0.0 : 1
            play(item, fromStart: true)
            await until { playback.isPlaying }
            await wait(4)
            await theater()
            say("\\(surroundings) at first \\(Self.amount), should be \\(right)")
            for hold in holds {
                Stage.hold = hold
                playback.setLayout(VideoLayout(shape: .sphere360))
                await wait(0.5)
                playback.setLayout(VideoLayout())
                await wait(hold - 0.6)
                let between = Self.amount
                await wait(10)
                say("\\(surroundings) back after \\(hold) s: \\(between), then \\(Self.amount), \\(Self.amount == right ? "right" : "WRONG")")
                guard Self.amount != right else { continue }
                await window()
                await theater()
                say("\\(surroundings) once more \\(Self.amount), should be \\(right)")
            }
            await window()
            playback.close()
            await wait(3)
        }
        say("done")
    }

    private func watchCaptions() async {
"""))
