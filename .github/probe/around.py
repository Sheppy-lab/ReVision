"""Temporary, after environment.py. Has the app say which scenes come and go, whoever they belong to, and lets a test ask it to pause
or for the theater, because a test can't reach every control of the system's player."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/AppModel.swift", ("""        followScenes()
    }
""", """        followScenes()
        followOrders()
        Task { await watchStage() }
    }

    /// What a test tells the app to do.
    private func followOrders() {
        for (order, act) in [
            ("pause", { [weak self] in self?.playback.pause() }), ("theater", { [weak self] in self?.enterTheater() }),
        ] as [(String, @MainActor () -> Void)] {
            Self.orders["revision.\\(order)"] = act
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), nil,
                { _, _, name, _, _ in
                    guard let name = name?.rawValue as String? else { return }
                    MainActor.assumeIsolated {
                        Logger().notice("SCENE order \\(name, privacy: .public)")
                        AppModel.orders[name]?()
                    }
                }, "revision.\\(order)" as CFString, nil, .deliverImmediately)
        }
    }
    private static var orders: [String: @MainActor () -> Void] = [:]

    private func watchStage() async {
        var last = ""
        while true {
            let scenes = UIApplication.shared.connectedScenes.map { "\\($0.session.role.rawValue.replacing("SceneSessionRole", with: " ")) \\($0.session.persistentIdentifier.suffix(6)) \\(["unattached", "active", "inactive", "background"][$0.activationState.rawValue + 1])" }
            let now = "stage \\(stage.space), leaving \\(stage.isLeaving), windows \\(stage.hasWindows), remote \\(stage.hasRemote), \\(playback.item?.title ?? "no video") \\(playback.isPlaying ? "plays" : "is paused"), \\(scenes.sorted())"
            if now != last { Logger().notice("SCENE STAGE \\(now, privacy: .public)") }
            last = now
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
"""), ("    private func changed(_ session: UISceneSession, isOpen: Bool) {\n", """    private func changed(_ session: UISceneSession, isOpen: Bool) {
        let about = "\\(session.role.rawValue) \\(session.persistentIdentifier) configuration \\(session.configuration.name ?? "none") delegate \\(session.scene?.delegate.map { "\\(type(of: $0))" } ?? "none") class \\(session.scene.map { "\\(type(of: $0))" } ?? "none")"
        Logger().notice("SCENE \\(isOpen ? "connects" : "disconnects", privacy: .public): \\(about, privacy: .public)")
"""))
