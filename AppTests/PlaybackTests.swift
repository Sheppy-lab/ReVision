import AVFoundation
import AVKit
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

    /// The Digital Crown can close the theater while the video is still loading, and then nobody's there to see it start.
    @Test func aVideoPausedWhileItLoadsDoesNotStart() async throws {
        let movie = try await TestMovie.make(width: 320, height: 180, seconds: 60)
        let item = SavedVideo(title: "Test", duration: 60, width: 320, height: 180)
        try library.add(item, movingMediaFrom: movie, thumbnail: nil)
        playback.open(item, at: 0)
        playback.pause()
        #expect(await eventually { playback.player.currentItem?.status == .readyToPlay })
        try await Task.sleep(for: .seconds(1))
        #expect(!playback.isPlaying)
        playback.togglePlaying()
        #expect(await eventually { playback.isPlaying && playback.time > 0 })
        playback.close()
    }

    @Test func quickSkipsAddUp() async throws {
        _ = try await open(seconds: 60)
        playback.togglePlaying()
        #expect(await eventually { !playback.isPlaying })
        let (start, jumps) = (playback.time, playback.jumps)
        for _ in 0..<3 { playback.skip(by: 10) }
        #expect(await eventually { playback.jumps == jumps + 3 })
        #expect(abs(playback.time - start - 30) < 0.1)
        #expect(abs(playback.player.currentTime().seconds - start - 30) < 0.1)
        playback.close()
    }

    @Test func changingTheFormatKeepsThePlace() async throws {
        let movie = try await TestMovie.make(width: 320, height: 180, seconds: 60)
        let item = SavedVideo(title: "Test", duration: 60, width: 320, height: 180, skipSegments: [SkipSegment(start: 0, end: 20, category: .sponsor)])
        try library.add(item, movingMediaFrom: movie, thumbnail: nil)
        playback.open(item, at: 40)
        #expect(await eventually { playback.isPlaying && playback.time > 40 })
        playback.close()

        // The same again, corrected in the moment between loading and playing.
        playback.open(item, at: 40)
        for _ in 0..<100_000 where playback.player.currentItem == nil { await Task.yield() }
        playback.setLayout(VideoLayout(eyes: .sideBySide))
        #expect(await eventually { playback.player.currentItem?.asset is AVComposition && playback.isPlaying && playback.time > 40.5 })
        #expect(playback.skipped == nil && playback.time < 59)
        playback.togglePlaying()
        #expect(await eventually { !playback.isPlaying })
        playback.setLayout(VideoLayout())
        #expect(await eventually { playback.player.currentItem?.asset is AVURLAsset })
        try await Task.sleep(for: .seconds(1))
        #expect(!playback.isPlaying, "a paused video should stay paused")
        playback.close()
        #expect(try #require(library.items.first).resumeTime > 40)
    }

    /// The system's player has a speed menu of its own, which goes through the player's `defaultRate`.
    @Test func aSpeedChosenInTheWindowCountsInTheTheater() async throws {
        _ = try await open(seconds: 60)
        playback.player.defaultRate = 1.5
        playback.noticeChoices()
        #expect(playback.speed == 1.5)
        playback.togglePlaying()
        #expect(await eventually { !playback.isPlaying })
        playback.togglePlaying()
        #expect(await eventually { playback.player.rate == 1.5 })
        #expect(AVPlaybackSpeed.systemDefaultSpeeds.allSatisfy { Playback.speeds.contains($0.rate) })
        playback.close()
    }

    @Test func onlyOrdinaryVideosCanBeBent() async throws {
        _ = try await open(seconds: 2)
        #expect(playback.canCurve)
        playback.setLayout(VideoLayout(eyes: .sideBySide))
        #expect(!playback.canCurve)
        playback.close()
        playback.open(SavedVideo(title: "Upright", width: 1080, height: 1920), at: 0)
        #expect(!playback.canCurve)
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
