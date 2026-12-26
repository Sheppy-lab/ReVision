import Foundation
import Testing

@testable import ReVisionCore

struct LibraryTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func makeMedia(_ contents: String = "video") throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(UUID()).download")
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test func keepsVideosBetweenLaunches() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(root: folder.appending(path: "Library"))
        var old = SavedVideo(title: "Old", addedAt: Date(timeIntervalSince1970: 1))
        let new = SavedVideo(
            videoID: "dQw4w9WgXcQ", title: "New", duration: 100, addedAt: Date(timeIntervalSince1970: 2), fileName: "video.mov",
            chapters: [Chapter(start: 0, end: 5, title: "Start")],
            skipSegments: [SkipSegment(start: 1, end: 4, category: .sponsor)],
            layout: VideoLayout(eyes: .sideBySide, shape: .dome180))
        let source = try makeMedia("old")
        try store.add(old, movingMediaFrom: source, thumbnail: Data([1]))
        try store.add(new, movingMediaFrom: makeMedia(), thumbnail: nil)
        #expect(!FileManager.default.fileExists(atPath: source.path))

        old.recordPlayback(at: 42)
        try store.save(old)
        #expect(try LibraryStore(root: store.root).load() == [new, old])
        #expect(try Data(contentsOf: store.mediaURL(for: old)) == Data("old".utf8))
        #expect(try Data(contentsOf: store.thumbnailURL(for: old.id)) == Data([1]))

        try store.delete(old.id)
        #expect(store.load() == [new])
    }

    @Test func damagedFoldersDontHideTheRest() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(root: folder.appending(path: "Library"))
        let good = SavedVideo(title: "Good", addedAt: Date(timeIntervalSince1970: 1))
        let missingMedia = SavedVideo(title: "No file")
        try store.add(good, movingMediaFrom: makeMedia(), thumbnail: nil)
        try store.add(missingMedia, movingMediaFrom: makeMedia(), thumbnail: nil)
        try FileManager.default.removeItem(at: store.mediaURL(for: missingMedia))
        try FileManager.default.createDirectory(at: store.root.appending(path: "junk"), withIntermediateDirectories: true)
        #expect(store.load() == [good])
    }

    @Test func aFailedImportLeavesNothingBehind() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(root: folder.appending(path: "Library"))
        #expect(throws: (any Error).self) {
            try store.add(SavedVideo(title: "x"), movingMediaFrom: folder.appending(path: "missing"), thumbnail: nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.root.path).isEmpty)
    }

    @Test func remembersWhereYouStopped() {
        var item = SavedVideo(title: "x", duration: 1000)
        item.recordPlayback(at: 300)
        #expect(item.resumeTime == 300 && item.watchedFraction == 0.3)
        item.recordPlayback(at: 2)  // barely started
        #expect(item.resumeTime == 0 && item.watchedFraction == nil)
        item.recordPlayback(at: 990)  // credits
        #expect(item.resumeTime == 0)

        var clip = SavedVideo(title: "short", duration: 60)
        clip.recordPlayback(at: 50)
        #expect(clip.resumeTime == 50)
        var unknown = SavedVideo(title: "no duration")
        unknown.recordPlayback(at: 50)
        #expect(unknown.resumeTime == 50 && unknown.watchedFraction == nil)
    }
}

struct SearchTests {
    let video = SavedVideo(title: "Café culture in Lisbon", channel: "Slow Travel")

    @Test(arguments: ["", " ", "cafe", "LISBON", "travel cafe", "cult"])
    func finds(search: String) {
        #expect(video.matches(search))
    }

    @Test(arguments: ["porto", "cafe porto"])
    func leavesOut(search: String) {
        #expect(!video.matches(search))
    }
}

struct VideoLayoutTests {
    @Test(arguments: [
        ("Swimming with sharks | VR180 3D 8K", VideoLayout(eyes: .sideBySide, shape: .dome180)),
        ("Rome in a 360° video (4K)", VideoLayout(shape: .sphere360)),
        ("360 Video: Roller Coaster", VideoLayout(shape: .sphere360)),
        ("Reef 180° VR", VideoLayout(eyes: .sideBySide, shape: .dome180)),
        ("Space Walk [3D SBS]", VideoLayout(eyes: .sideBySide)),
        ("Some.Film.2009.1080p.3D.HOU.mkv", VideoLayout(eyes: .topBottom)),
        ("Some.Film.2009.1080p.HSBS.mkv", VideoLayout(eyes: .sideBySide)),
        ("[SBS Inkigayo] Live stage", VideoLayout()),
        ("LAL vs HOU full game highlights", VideoLayout()),
        ("Every Xbox 360 video game, ranked", VideoLayout()),
        ("Galaxy Tab 3D gaming test", VideoLayout()),
        ("Learn a 180° turn on skis", VideoLayout()),
        ("Xbox 360 retrospective", VideoLayout()),
        ("How 3D films work", VideoLayout()),
        ("My house tour", VideoLayout()),
    ])
    func guessesFromTitles(title: String, layout: VideoLayout) {
        #expect(VideoLayout(guessedFromTitle: title) == layout)
    }

    @Test func undoesSqueezed3D() {
        let half = VideoLayout(eyes: .sideBySide)
        #expect(half.aspectRatio(frameWidth: 1920, frameHeight: 1080) == 16.0 / 9)
        #expect(half.pixelAspectRatio(frameWidth: 1920, frameHeight: 1080)! == (2, 1))
        #expect(half.aspectRatio(frameWidth: 3840, frameHeight: 1080) == 16.0 / 9)
        #expect(half.pixelAspectRatio(frameWidth: 3840, frameHeight: 1080) == nil)

        let stacked = VideoLayout(eyes: .topBottom)
        #expect(stacked.aspectRatio(frameWidth: 1920, frameHeight: 1080) == 16.0 / 9)
        #expect(stacked.aspectRatio(frameWidth: 1920, frameHeight: 2160) == 16.0 / 9)

        #expect(VideoLayout().aspectRatio(frameWidth: 1080, frameHeight: 1920) == 9.0 / 16)
        #expect(VideoLayout().aspectRatio(frameWidth: 0, frameHeight: 0) == 16.0 / 9)
        // Domes are square per eye already; squeezing would distort them.
        #expect(VideoLayout(eyes: .sideBySide, shape: .dome180).pixelAspectRatio(frameWidth: 4096, frameHeight: 2048) == nil)
    }
}
