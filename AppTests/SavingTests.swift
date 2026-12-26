import Foundation
import ReVisionCore
import Testing

@testable import ReVision

/// The stand-in companion, started with `python3 companion/tests/serve_for_tests.py 8733`.
private enum TestCompanion {
    static let address = URL(string: "http://127.0.0.1:8733")!

    static var isRunning: Bool {
        get async { (try? await CompanionClient(address: address).hello()) == "Test Mac" }
    }
}

/// Goes the whole way with a real companion: pair, save, copy, play.
@Suite(.serialized, .enabled("companion/tests/serve_for_tests.py isn't running") { await TestCompanion.isRunning })
struct SavingTests {
    private let library: Library
    private let mac = MacConnection()
    private let preferences: Preferences
    private let downloads: DownloadCenter

    init() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        library = Library(store: try LibraryStore(root: folder))
        preferences = Preferences(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        try await mac.pair(with: TestCompanion.address, code: "123456")
        downloads = DownloadCenter(
            library: library, mac: mac, preferences: preferences, file: folder.appending(path: "downloads.json"),
            transfers: TransferSession(identifier: UUID().uuidString))
    }

    @Test func aSavedVideoArrivesAndPlays() async throws {
        let link = try #require(YouTubeLink(text: "https://youtu.be/ordinaryvid"))
        downloads.save(link)
        #expect(downloads.isSaving(link))
        #expect(await eventually { !library.items.isEmpty }, "\(downloads.downloads)")
        let item = try #require(library.items.first)
        #expect(item.title == "A test video")
        #expect(downloads.isSaved(link) && downloads.downloads.isEmpty)
        #expect(FileManager.default.fileExists(atPath: library.thumbnailURL(for: item).path))

        let playback = Playback(library: library, preferences: preferences)
        playback.open(item, at: 0)
        #expect(await eventually { playback.time > 0.5 }, "\(playback.problem ?? "no problem reported")")
        #expect(playback.duration > 1.5)
        playback.close()
        #expect(try #require(library.items.first).lastPlayedAt != nil)
    }

    @Test func aVideoThatCannotBeSavedSaysWhy() async throws {
        downloads.save(try #require(YouTubeLink(videoID: "unavailable")))
        #expect(await eventually { downloads.downloads.first?.isFailed == true })
        #expect(downloads.downloads.first?.stage == .failed("Video unavailable. This video is private"))
        #expect(library.items.isEmpty)

        downloads.save(try #require(YouTubeLink(videoID: "unavailable")))
        #expect(downloads.downloads.count == 1 && downloads.downloads.first?.isFailed == false, "asking again replaces the failed try")
    }

    @Test func theMacTurnsUpByItself() async {
        mac.startLooking()
        #expect(await eventually { mac.nearby.contains { $0.name == "Test Mac" && $0.address == TestCompanion.address } }, "\(mac.nearby)")
        #expect(!mac.isLookingForbidden)
        mac.stopLooking()
        #expect(mac.nearby.isEmpty)
    }

    @Test func pairingOutlastsTheApp() async throws {
        let relaunched = MacConnection()
        #expect(relaunched.paired?.name == "Test Mac")
        await relaunched.checkReachability()
        #expect(relaunched.isReachable)
        relaunched.forget()
        #expect(MacConnection().paired == nil)
    }
}
