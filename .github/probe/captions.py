"""Temporary. Has the app walk between its window and the theater by itself, while it says which captions are selected."""
from pathlib import Path


def edit(path, *swaps):
    file = Path(path)
    text = file.read_text()
    for old, new in swaps:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    file.write_text(text)


edit("App/AppModel.swift", ("import SwiftUI\n", "import MediaAccessibility\nimport SwiftUI\nimport os\n"), ("""        followScenes()
    }
""", """        followScenes()
        Task { await watchCaptions() }
        if let mode = ProcessInfo.processInfo.environment["CAPTIONS"] { Task { await tour(mode) } }
    }

    private func watchCaptions() async {
        var last = ""
        while true {
            let now = "\\(stage.space) \\(playback.captionState)"
            if now != last { Logger().notice("CAPTIONS \\(now, privacy: .public)") }
            last = now
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The simulator is muted, and then the system shows captions by itself. Headsets mostly aren't.
    private func turnUpTheSound() {
        for name in ["MediaExperience", "Celestial"] { _ = dlopen("/System/Library/PrivateFrameworks/\\(name).framework/\\(name)", RTLD_NOW) }
        let (shared, set) = (Selector(("sharedAVSystemController")), Selector(("setActiveCategoryVolumeTo:")))
        guard let type = NSClassFromString("AVSystemController") as? NSObject.Type, type.responds(to: shared),
            let controller = type.perform(shared)?.takeUnretainedValue() as? NSObject, controller.responds(to: set)
        else { return Logger().notice("CAPTIONS sound: there's no system controller") }
        typealias Set = @convention(c) (NSObject, Selector, Float) -> Bool
        let hasWorked = unsafeBitCast(controller.method(for: set), to: Set.self)(controller, set, 0.6)
        Logger().notice("CAPTIONS sound turned up: \\(hasWorked, privacy: .public)")
    }

    private func tour(_ mode: String) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func until(_ condition: () -> Bool) async {
            for _ in 0..<1200 where !condition() { await wait(0.1) }
        }
        func picture(_ name: String) async {
            Logger().notice("CAPTIONS \\(mode, privacy: .public) picture \\(name, privacy: .public)")
            var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: "\\(mode)-\\(name)"))
            request.httpMethod = "POST"
            request.timeoutInterval = 120
            _ = try? await URLSession.shared.data(for: request)
        }
        func theater() async {
            enterTheater()
            await until { stage.space == .theater && stage.hasRemote }
            await wait(8)
        }
        func window() async {
            stage.askToLeave()
            await until { stage.space == .closed && !stage.hasRemote }
            await wait(10)
        }
        MACaptionAppearanceSetDisplayType(.user, .automatic)
        if ProcessInfo.processInfo.environment["SOUND"] == "true" { turnUpTheSound() }
        let title = ProcessInfo.processInfo.environment["TITLE"] ?? "Sunset"
        await until { library.items.contains { $0.title.hasPrefix(title) } }
        await wait(5)
        guard let item = library.items.first(where: { $0.title.hasPrefix(title) }) else { return }
        play(item, fromStart: true)
        await until { playback.isPlaying }
        await wait(12)
        await picture("1-window")
        await theater()
        await picture("2-theater")
        NotificationCenter.default.post(name: .init("OPTIONS"), object: nil)
        await wait(5)
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first?.bounds.height }
        Logger().notice("CAPTIONS \\(mode, privacy: .public) heights of the windows \\("\\(windows)", privacy: .public)")
        await picture("2-theater-options")
        NotificationCenter.default.post(name: .init("OPTIONS"), object: nil)
        await wait(3)
        playback.showsCaptions = true
        await wait(4)
        await picture("3-theater-on")
        await window()
        await picture("4-window-on")
        await theater()
        await picture("5-theater-on")
        playback.showsCaptions = false
        await wait(3)
        await window()
        await picture("6-window-off")
        await theater()
        await picture("7-theater-off")
        await window()
        playback.close()
        await wait(3)
        playback.showsCaptions = true
        play(item, fromStart: true)
        await until { playback.isPlaying }
        await wait(12)
        await picture("8-window-saved-on")
        playback.close()
        await wait(3)
        playback.showsCaptions = false
        play(item, fromStart: true)
        await until { playback.isPlaying }
        await wait(12)
        await picture("9-window-saved-off")
        playback.close()
        await wait(3)
        await picture("done")
    }
"""))
edit("App/Player/Playback.swift", ("import AVFoundation\n", "import AVFoundation\nimport os\n"), ("""    var hasCaptions: Bool { captions != nil }
""", """    var hasCaptions: Bool { captions != nil }

    var captionState: String {
        guard let item = player.currentItem else { return "no video" }
        guard let captions else { return "no captions" }
        let media = item.currentMediaSelection
        let selected = media.selectedMediaOption(in: captions.group)
        let what = selected.map { "\\($0.displayName)\\($0 == captions.option ? "" : " (not ours)")\\($0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) ? " (forced only)" : "")" } ?? "nothing"
        return "selected \\(what), automatic \\(media.mediaSelectionCriteriaCanBeAppliedAutomatically(to: captions.group)), heard \\(caption ?? "nothing"), switch \\(showsCaptions), system \\(MACaptionAppearanceGetDisplayType(.user).rawValue), volume \\(AVAudioSession.sharedInstance().outputVolume)\\(player.isMuted ? " muted" : ""), playing \\(isPlaying)"
    }

    static let variant = ProcessInfo.processInfo.environment["VARIANT"] ?? ""

    private func selectionChanged() {
        Logger().notice("CAPTIONS changed: \\(self.captionState, privacy: .public)")
    }
"""), ("""            self.captions = captions
""", """            self.captions = captions
            Logger().notice("CAPTIONS sound: \\(String(describing: language), privacy: .public)")
            for option in captions?.group.options ?? [] {
                Logger().notice("CAPTIONS option \\(option.displayName, privacy: .public), language \\(option.extendedLanguageTag ?? "none", privacy: .public), forced only \\(option.hasMediaCharacteristic(.containsOnlyForcedSubtitles), privacy: .public), default \\(option == captions?.group.defaultOption, privacy: .public)")
            }
"""), ("""        guard let captions, let current = player.currentItem else { return }
        let selected = """, """        guard let captions, let current = player.currentItem else { return }
        Logger().notice("CAPTIONS taking over the choice")
        let selected = """), ("""        self.preferences = preferences
""", """        self.preferences = preferences
        NotificationCenter.default.addObserver(forName: AVPlayerItem.mediaSelectionDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.selectionChanged() }
        }
"""), ("""            let picture = try await asset""", """            let language = try? await asset.loadTracks(withMediaType: .audio).first?.load(.languageCode, .extendedLanguageTag)
            let picture = try await asset"""))
edit("companion/tests/fake_ytdlp.py", (""""language=eng", str(path)]""", """"language=eng", *(["-metadata:s:a:0", "language=eng"] if video_id == "auroraedemo" else []), str(path)]"""))
edit("UITests/TourTests.swift", ("""        let app = XCUIApplication()
        app.launch()
""", """        let app = XCUIApplication()
        app.launchEnvironment["VARIANT"] = ProcessInfo.processInfo.environment["VARIANT"] ?? ""
        app.launch()
"""))
edit("App/Theater/RemoteWindow.swift", ("import SwiftUI\n", "import SwiftUI\nimport os\n"), ("""        .fixedSize(horizontal: false, vertical: true)  // the window grows only as far as this could shrink
""", """        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { Logger().notice("CAPTIONS height of the remote's content \\(Double($0), privacy: .public)") }
        .onReceive(NotificationCenter.default.publisher(for: .init("OPTIONS"))) { _ in withAnimation { isAdjusting.toggle() } }
"""))
edit("App/Player/PlayerView.swift", ("import AVKit\n", "import AVKit\nimport os\n"), ("""        let controller = AVPlayerViewController()
""", """        let controller = AVPlayerViewController()
        Logger().notice("CAPTIONS setting before the player \\(captionSetting.rawValue, privacy: .public), and after \\(MACaptionAppearanceGetDisplayType(.user).rawValue, privacy: .public)")
        if Playback.variant.contains("restrict") {
            let can = controller.responds(to: Selector(("setAllowedSubtitleOptionLanguages:")))
            Logger().notice("CAPTIONS languages can be restricted: \\(can, privacy: .public)")
            if can { controller.setValue(["en"], forKey: "allowedSubtitleOptionLanguages") }
        }
"""))
