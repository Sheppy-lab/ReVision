import AVFoundation
import MediaPlayer
import ReVisionCore
import Testing

@testable import ReVision

@Suite(.serialized)
struct PlaybackTests {
    private let library: Library
    private let playback: Playback

    init() throws {
        library = Library(store: try LibraryStore(root: URL.temporaryDirectory.appending(path: UUID().uuidString)))
        playback = Playback(library: library, preferences: Preferences(defaults: try #require(UserDefaults(suiteName: UUID().uuidString))))
    }

    private func open(seconds: Int) async throws -> SavedVideo {
        let movie = try await TestMovie.make(width: 320, height: 180, seconds: seconds)
        let item = SavedVideo(title: "Test", channel: "Channel", duration: Double(seconds), width: 320, height: 180)
        try library.add(item, movingMediaFrom: movie, thumbnail: nil)
        playback.open(item, at: 0)
        #expect(await eventually { playback.isPlaying && playback.time > 0 }, "\(playback.problem ?? "no problem reported")")
        return item
    }

    @Test func playAgainAfterTheEnd() async throws {
        _ = try await open(seconds: 2)
        #expect(await eventually { !playback.isPlaying && playback.time > 1.5 })
        playback.togglePlaying()
        #expect(await eventually { playback.isPlaying && playback.time < 1.5 })
        playback.close()
    }

    @Test func quickSkipsAddUp() async throws {
        _ = try await open(seconds: 60)
        playback.togglePlaying()
        #expect(await eventually { !playback.isPlaying })
        let start = playback.time
        for _ in 0..<3 { playback.skip(by: 10) }
        #expect(await eventually { playback.jumps == 3 })
        #expect(abs(playback.time - start - 30) < 0.1)
        #expect(abs(playback.player.currentTime().seconds - start - 30) < 0.1)
        playback.close()
    }

    @Test func aDamagedFileSaysSo() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).mp4")
        try Data("this is no video".utf8).write(to: file)
        let item = SavedVideo(title: "Broken")
        try library.add(item, movingMediaFrom: file, thumbnail: nil)
        playback.open(item, at: 0)
        #expect(await eventually { playback.problem != nil })
        playback.close()
        #expect(playback.problem == nil && playback.item == nil)
    }

    @Test func headphonesKnowWhatsPlaying() async throws {
        let item = try await open(seconds: 60)
        let headphones = HeadphoneControls()
        headphones.turnOn(for: playback)
        headphones.update(from: playback, thumbnail: nil)
        let info = try #require(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        #expect(info[MPMediaItemPropertyTitle] as? String == item.title)
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)
        headphones.turnOff()
        #expect(MPNowPlayingInfoCenter.default().nowPlayingInfo == nil)
        playback.close()
    }
}
