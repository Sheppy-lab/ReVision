import AVFoundation
import ReVisionCore
import Testing

@testable import ReVision

/// Asks visionOS itself what it makes of a video once ReVision has labelled it.
struct LayoutTests {
    private nonisolated static let formats: [(VideoLayout, Set<AVAssetPlaybackConfigurationOption>)] = [
        (VideoLayout(), []),
        (VideoLayout(eyes: .sideBySide), [.stereoVideo]),
        (VideoLayout(eyes: .topBottom), [.stereoVideo]),
        (VideoLayout(eyes: .mono, shape: .sphere360), [.nonRectilinearProjection]),
        (VideoLayout(eyes: .sideBySide, shape: .dome180), [.stereoVideo, .nonRectilinearProjection]),
        (VideoLayout(eyes: .topBottom, shape: .sphere360), [.stereoVideo, .nonRectilinearProjection]),
    ]

    @Test(arguments: formats)
    func theSystemRecognisesTheFormat(layout: VideoLayout, expected: Set<AVAssetPlaybackConfigurationOption>) async throws {
        let movie = try await TestMovie.make(width: 1920, height: 960)
        defer { try? FileManager.default.removeItem(at: movie) }

        let asset = try await PlayableAsset.make(from: movie, layout: layout)
        let recognised = await AVAssetPlaybackAssistant(asset: asset).playbackConfigurationOptions
        #expect(Set(recognised) == expected)
        #expect(try await asset.load(.isPlayable))
        #expect(abs(try await asset.load(.duration).seconds - 1) < 0.1)
    }
}
