import Foundation
import MediaAccessibility
import ReVisionCore
import Testing

@testable import ReVision

/// The stand-in companion, started the way the README says.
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

    /// The system copies videos in the background, once nothing else wants to run. On a busy Mac that can take minutes.
    private func hasArrived() async -> Bool {
        await eventually(within: .seconds(900)) { !library.items.isEmpty }
    }

    @Test func aSavedVideoArrivesAndPlays() async throws {
        let link = try #require(YouTubeLink(text: "https://youtu.be/ordinaryvid"))
        downloads.save(link)
        #expect(downloads.isSaving(link))
        #expect(await hasArrived(), "\(downloads.downloads)")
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

    @Test func captionsComeAlongInEveryFormat() async throws {
        downloads.save(try #require(YouTubeLink(videoID: "ordinaryvid")))
        #expect(await hasArrived(), "\(downloads.downloads)")
        var item = try #require(library.items.first)
        let playback = Playback(library: library, preferences: preferences)
        let setting = MACaptionAppearanceGetDisplayType(.user)
        defer { MACaptionAppearanceSetDisplayType(.user, setting) }
        playback.showsCaptions = true
        for layout in [VideoLayout(), VideoLayout(eyes: .sideBySide), VideoLayout(shape: .sphere360)] {
            item.layout = layout
            playback.open(item, at: 0)
            #expect(await eventually { playback.caption == "Hello from the captions" }, "\(layout), has captions: \(playback.hasCaptions)")
            #expect(playback.showsCaptions)
            playback.close()
        }
        playback.open(item, at: 0)
        #expect(await eventually { playback.hasCaptions && playback.time > 0.5 })
        playback.showsCaptions = false
        #expect(!playback.showsCaptions && playback.caption == nil)
        playback.close()
    }

    /// Most headsets are set to show captions to those who need them. That takes knowing which language a video is in.
    @Test func captionsComeOnByThemselvesForForeignLanguages() async throws {
        let setting = MACaptionAppearanceGetDisplayType(.user)
        defer { MACaptionAppearanceSetDisplayType(.user, setting) }
        MACaptionAppearanceSetDisplayType(.user, .automatic)
        let playback = Playback(library: library, preferences: preferences)
        for (id, isForeign) in [("ordinaryvid", false), ("foreignfilm", true)] {
            downloads.save(try #require(YouTubeLink(videoID: id)))
            #expect(await hasArrived(), "\(downloads.downloads)")
            let item = try #require(library.items.first)
            playback.open(item, at: 0)
            #expect(await eventually { playback.hasCaptions && playback.time > 1 })
            #expect(await eventually { playback.showsCaptions == isForeign }, "\(id)")
            #expect(playback.caption == (isForeign ? "Hello from the captions" : nil), "\(id)")
            playback.showsCaptions = false
            #expect(await eventually { !playback.showsCaptions && playback.caption == nil }, "\(id)")
            MACaptionAppearanceSetDisplayType(.user, .automatic)
            playback.close()
            library.delete(item)
        }
    }

    @Test func cancellingStopsTheMacToo() async throws {
        let endless = try #require(YouTubeLink(videoID: "neverending"))
        for moment in [0, 2, 10, 300] {
            downloads.save(endless)
            try await Task.sleep(for: .milliseconds(moment))
            downloads.cancel(try #require(downloads.downloads.first).id)
        }
        // The Mac takes one video at a time, so another only gets through once it has let go of those.
        downloads.save(try #require(YouTubeLink(videoID: "ordinaryvid")))
        #expect(await hasArrived(), "\(downloads.downloads)")
    }

    @Test func aVideoThatCannotBeSavedSaysWhy() async throws {
        downloads.save(try #require(YouTubeLink(videoID: "unavailable")))
        #expect(await eventually { downloads.downloads.first?.isFailed == true })
        #expect(downloads.downloads.first?.stage == .failed("Video unavailable. This video is private"))
        #expect(library.items.isEmpty)

        downloads.save(try #require(YouTubeLink(videoID: "unavailable")))
        #expect(downloads.downloads.count == 1 && downloads.downloads.first?.isFailed == false, "asking again replaces the failed try")
    }

    @Test func theMacTurnsUpByItself() async throws {
        let looking = Task { await mac.look() }
        // The first time, macOS asks whether it may, and somebody has to notice.
        #expect(await eventually(within: .seconds(900)) { mac.nearby.contains { $0.name == "Test Mac" } }, "\(mac.nearby)")
        #expect(!mac.isLookingForbidden)
        let address = try #require(mac.nearby.first { $0.name == "Test Mac" }).address
        looking.cancel()
        #expect(await eventually { mac.nearby.isEmpty })

        // It goes by a name, and by a number that someone might type instead.
        let name = try #require(address.host())
        #expect(name.hasSuffix(".local"), "serve_for_tests.py should be told what this Mac is called")
        let number = try #require(MacConnection.address(from: number(of: name)))
        for address in [address, number] {
            #expect(try await CompanionClient(address: address).hello() == "Test Mac", "\(address)")
        }
    }

    /// The network address behind a name, such as 192.168.1.20.
    private func number(of name: String) throws -> String {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        var addresses: UnsafeMutablePointer<addrinfo>?
        try #require(getaddrinfo(name, nil, &hints, &addresses) == 0)
        defer { freeaddrinfo(addresses) }
        let address = try #require(addresses?.pointee.ai_addr)
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) }
    }

    @Test func pairingAgainPicksUpWhereItStopped() async throws {
        Keychain.write("a token the Mac has never seen", to: "companion")
        let stranger = MacConnection()
        #expect(stranger.paired != nil)
        let downloads = DownloadCenter(
            library: library, mac: stranger, preferences: preferences, file: .temporaryDirectory.appending(path: UUID().uuidString),
            transfers: TransferSession(identifier: UUID().uuidString))
        downloads.save(try #require(YouTubeLink(videoID: "ordinaryvid")))
        #expect(await eventually { stranger.paired == nil }, "Settings should offer to pair again")
        #expect(downloads.downloads.first?.stage == .waiting)
        try await stranger.pair(with: TestCompanion.address, code: "123 456")
        #expect(await hasArrived(), "\(downloads.downloads)")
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
