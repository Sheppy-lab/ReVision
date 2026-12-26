import Foundation

/// A video kept on the headset.
public struct SavedVideo: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// The YouTube ID, or nil for a video that came from Files.
    public var videoID: String?
    public var title: String
    public var channel: String?
    public var duration: Double?
    public var addedAt: Date
    /// The video's name inside its folder, such as "video.mp4".
    public var fileName: String
    public var byteCount: Int64
    public var width: Int?
    public var height: Int?
    public var chapters: [Chapter]
    public var skipSegments: [SkipSegment]
    /// How the picture is packed, which the viewer can correct while watching.
    public var layout: VideoLayout
    /// Where playback stopped, in seconds. Zero when unwatched or finished.
    public var resumeTime: Double
    public var lastPlayedAt: Date?

    public init(
        id: UUID = UUID(), videoID: String? = nil, title: String, channel: String? = nil, duration: Double? = nil,
        addedAt: Date = .now, fileName: String = "video.mp4", byteCount: Int64 = 0, width: Int? = nil, height: Int? = nil, chapters: [Chapter] = [],
        skipSegments: [SkipSegment] = [], layout: VideoLayout = VideoLayout(), resumeTime: Double = 0, lastPlayedAt: Date? = nil
    ) {
        self.id = id
        self.videoID = videoID
        self.title = title
        self.channel = channel
        self.duration = duration
        self.addedAt = addedAt
        self.fileName = fileName
        self.byteCount = byteCount
        self.width = width
        self.height = height
        self.chapters = chapters
        self.skipSegments = skipSegments
        self.layout = layout
        self.resumeTime = resumeTime
        self.lastPlayedAt = lastPlayedAt
    }

    /// How much has been watched, from 0 to 1, or nil if there's nothing worth showing.
    public var watchedFraction: Double? {
        guard let duration, duration > 0, resumeTime > 0 else { return nil }
        return min(resumeTime / duration, 1)
    }

    /// Whether every word of a search appears in the title or the channel, whatever the case or accents.
    public func matches(_ search: String) -> Bool {
        let text = title + " " + (channel ?? "")
        return search.split(separator: " ").allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Remembers where playback stopped. The first few seconds and the credits count as "start over".
    public mutating func recordPlayback(at time: Double, on date: Date = .now) {
        lastPlayedAt = date
        let end = duration ?? .infinity
        resumeTime = time < 5 || time > end - min(15, end * 0.05) ? 0 : time
    }
}

public struct Chapter: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var title: String

    public init(start: Double, end: Double, title: String) {
        self.start = start
        self.end = end
        self.title = title
    }
}

/// How a frame maps onto what each eye sees.
public struct VideoLayout: Codable, Hashable, Sendable {
    public enum Eyes: String, Codable, CaseIterable, Sendable {
        case mono, sideBySide, topBottom
    }

    public enum Shape: String, Codable, CaseIterable, Sendable {
        case screen, dome180, sphere360
    }

    public var eyes: Eyes
    public var shape: Shape

    public init(eyes: Eyes = .mono, shape: Shape = .screen) {
        self.eyes = eyes
        self.shape = shape
    }

    /// Guesses from the words uploaders put in titles. A wrong guess spoils an ordinary video, and a missed one
    /// is quick to correct, so words with other meanings need company: SBS is also a broadcaster, and HOU a team.
    public init(guessedFromTitle title: String) {
        let words = Set(title.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "°") }.map(String.init))
        func has(_ candidates: String...) -> Bool { !words.isDisjoint(with: candidates) }
        self.init()
        if has("vr180", "180vr") || (has("180", "180°") && has("vr")) {
            shape = .dome180
            eyes = .sideBySide
        } else if has("vr360", "360vr") || (has("360", "360°") && has("video", "vr") && !has("xbox")) {
            shape = .sphere360
        }
        let mentions3D = has("3d", "vr") || shape != .screen
        if has("hsbs") || (has("sbs") && mentions3D) {
            eyes = .sideBySide
        } else if has("htab") || (has("hou") && mentions3D) {
            eyes = .topBottom
        }
    }
}
