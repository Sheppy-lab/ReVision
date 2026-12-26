import MediaPlayer
import ReVisionCore
import UIKit

/// Lets AirPods, keyboards and Control Center work the theater. In the window, the system's own player
/// does this, so it's only on while the big screen is.
final class HeadphoneControls {
    private var handlers: [(command: MPRemoteCommand, target: Any)] = []
    private var artwork: (id: SavedVideo.ID, picture: MPMediaItemArtwork)?

    func turnOn(for playback: Playback) {
        guard handlers.isEmpty else { return }
        let commands = MPRemoteCommandCenter.shared()
        commands.skipBackwardCommand.preferredIntervals = [10]
        commands.skipForwardCommand.preferredIntervals = [30]
        handle(commands.playCommand) { if !playback.isPlaying { playback.togglePlaying() } }
        handle(commands.pauseCommand) { if playback.isPlaying { playback.togglePlaying() } }
        handle(commands.togglePlayPauseCommand) { playback.togglePlaying() }
        handle(commands.skipBackwardCommand) { playback.skip(by: -10) }
        handle(commands.skipForwardCommand) { playback.skip(by: 30) }
    }

    func turnOff() {
        guard !handlers.isEmpty else { return }  // or it would wipe out what the system's player tells about its video
        for (command, target) in handlers { command.removeTarget(target) }
        handlers = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Tells the system what's playing. It counts the seconds itself, so this is only needed when something changes.
    func update(from playback: Playback, thumbnail: URL?) {
        guard !handlers.isEmpty, let item = playback.item else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyPlaybackDuration: playback.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.time,
            MPNowPlayingInfoPropertyPlaybackRate: playback.isPlaying ? Double(playback.speed) : 0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        info[MPMediaItemPropertyArtist] = item.channel
        if artwork?.id != item.id {
            let image = thumbnail.flatMap { UIImage(contentsOfFile: $0.path) }
            // The system asks for the picture from a thread of its own.
            artwork = image.map { image in (item.id, MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }) }
        }
        info[MPMediaItemPropertyArtwork] = artwork?.picture
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func handle(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
        let target = command.addTarget { @Sendable _ in
            Task { @MainActor in action() }
            return .success
        }
        handlers.append((command, target))
    }
}
