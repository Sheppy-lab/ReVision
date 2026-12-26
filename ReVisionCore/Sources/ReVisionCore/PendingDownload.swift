import Foundation

/// A video someone asked to keep, on its way from YouTube to their Mac to their headset.
///
/// It's saved to disk as it goes, so taking the headset off halfway loses nothing.
public struct PendingDownload: Codable, Identifiable, Equatable, Sendable {
    public enum Stage: Codable, Equatable, Sendable {
        /// The Mac hasn't been told yet.
        case waiting
        /// The Mac is working on it.
        case onMac(CompanionJob.State)
        /// The finished file is moving to the headset.
        case copying
        case failed(String)
    }

    public let id: UUID
    public let link: YouTubeLink
    public let quality: VideoQuality
    public private(set) var stage: Stage = .waiting
    public private(set) var jobID: String?
    /// How far through the current stage it is, from 0 to 1, when that's known.
    public private(set) var progress: Double?
    /// Bytes per second, when that's known.
    public private(set) var speed: Double?
    public private(set) var video: CompanionJob.Video?
    public private(set) var media: CompanionJob.Media?

    public init(link: YouTubeLink, quality: VideoQuality) {
        self.id = UUID()
        self.link = link
        self.quality = quality
    }

    /// Takes in the Mac's latest word on the download.
    public mutating func update(from job: CompanionJob) {
        jobID = job.id
        video = job.video ?? video
        media = job.media ?? media
        progress = job.progress
        speed = job.speed
        switch job.state {
        case .queued, .preparing, .downloading, .converting:
            stage = .onMac(job.state)
        case .ready where media != nil:
            stage = .copying
        case .ready, .failed:
            fail(job.error ?? "The Mac couldn't download this video.")
        }
    }

    public mutating func copied(_ bytes: Int64) {
        guard stage == .copying, let total = media?.bytes, total > 0 else { return }
        progress = min(Double(bytes) / Double(total), 1)
    }

    public mutating func fail(_ message: String) {
        stage = .failed(message)
        progress = nil
        speed = nil
    }

    /// Goes back to the beginning, either to try again or because the Mac lost track of it.
    public mutating func restart() {
        stage = .waiting
        jobID = nil
        progress = nil
        speed = nil
        media = nil
    }

    public var isFailed: Bool {
        if case .failed = stage { true } else { false }
    }

    /// The library entry for the finished file.
    public func savedVideo(byteCount: Int64) -> SavedVideo {
        let title = video?.title ?? link.videoID
        return SavedVideo(
            id: id, videoID: link.videoID, title: title, channel: video?.channel, duration: video?.duration,
            byteCount: byteCount, width: media?.width, height: media?.height, chapters: video?.chapters ?? [],
            skipSegments: video?.segments ?? [], layout: media?.layout ?? VideoLayout(guessedFromTitle: title), resumeTime: link.startTime ?? 0)
    }
}
