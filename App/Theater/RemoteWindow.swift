import ReVisionCore
import SwiftUI

/// Playback controls and viewing options, within reach while the picture is on the big screen.
struct RemoteWindow: View {
    @Environment(AppModel.self) private var model
    private var actions = SceneActions()
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAdjusting = false

    var body: some View {
        let playback = model.playback
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(playback.item?.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
                Text(playback.chapter?.title ?? playback.item?.channel ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let problem = playback.problem {
                Label("Can't play this video. \(problem)", systemImage: "exclamationmark.triangle")
            } else {
                Scrubber(playback: playback)
            }

            HStack(spacing: 16) {
                SpeedMenu(playback: playback)
                Button("Back 10 seconds", systemImage: "gobackward.10") { playback.skip(by: -10) }
                Button(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill") {
                    playback.togglePlaying()
                }
                .controlSize(.extraLarge)
                Button("Forward 30 seconds", systemImage: "goforward.30") { playback.skip(by: 30) }
                Toggle("Captions", systemImage: "captions.bubble", isOn: Bindable(playback).showsCaptions)
                    .toggleStyle(.button)
                    .disabled(!playback.hasCaptions)
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)

            if let skipped = playback.skipped {
                Button("Skipped \(skipped.category.name) · Go back") { playback.watchSkipped() }
                    .transition(.opacity)
            }

            HStack {
                Toggle("Viewing options", systemImage: "slider.horizontal.3", isOn: $isAdjusting.animation())
                    .toggleStyle(.button)
                Menu("Format", systemImage: "view.3d") { FormatPickers(playback: playback).pickerStyle(.inline) }
                Spacer()
                Button("Leave theater", systemImage: "arrow.down.right.and.arrow.up.left") { model.stage.askToLeave() }
                    .disabled(model.stage.isLeaving)
            }

            if isAdjusting {
                Divider()
                ViewingControls()
            }
        }
        .padding(28)
        .frame(width: 640)
        .fixedSize(horizontal: false, vertical: true)  // the window grows only as far as this could shrink
        .animation(.default, value: playback.skipped)
        .onAppear { playback.noticeSpeed() }
        .background { WindowWatcher { name in model.stage.opened(.remote, name: name) } }
        .onChange(of: model.stage.needsOtherSpace, initial: true) {
            if model.stage.needsOtherSpace { Task { await model.stage.changeSpace(with: actions) } }
        }
        .onChange(of: isLeftBehind, initial: true) {
            if isLeftBehind { Task { await model.stage.handOverToMain(with: actions) } }
        }
    }

    /// Whether the theater closed without this window, which is what the Digital Crown and another app's space do. That
    /// app hides this one, and only an app that's being looked at can open a window.
    private var isLeftBehind: Bool { model.stage.space != .theater && scenePhase == .active }
}

private struct Scrubber: View {
    let playback: Playback
    /// Where the viewer has dragged to. The video only jumps there once they let go.
    @State private var dragged: Double?

    var body: some View {
        let time = dragged ?? playback.time
        VStack(spacing: 6) {
            Slider(value: Binding { time } set: { dragged = $0 }, in: 0...max(playback.duration, 1)) {
                Text("Position")
            } onEditingChanged: { isDragging in
                guard !isDragging, let target = dragged else { return }
                playback.seek(to: target)
                dragged = nil
            }
            HStack {
                Text(clock(time))
                Spacer()
                Text("-" + clock(max(playback.duration - time, 0)))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}

/// "4:07" or "1:02:03".
func clock(_ seconds: Double) -> String {
    let duration = Duration.seconds(seconds.rounded(.down))
    return duration.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
}

private struct SpeedMenu: View {
    @Bindable var playback: Playback

    var body: some View {
        Menu("Speed", systemImage: "gauge.with.dots.needle.67percent") {
            Picker("Speed", selection: $playback.speed) {
                ForEach(Playback.speeds, id: \.self) { speed in
                    Text("\(speed.formatted())×").tag(speed)
                }
            }
        }
    }
}
