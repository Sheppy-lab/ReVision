import Foundation
import Testing

@testable import ReVisionCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

struct PendingDownloadTests {
    private func job(_ json: String) throws -> CompanionJob {
        try JSONDecoder().decode(CompanionJob.self, from: Data(json.utf8))
    }

    @Test func goesFromLinkToLibrary() throws {
        var download = PendingDownload(link: YouTubeLink(videoID: "dQw4w9WgXcQ", startTime: 12)!, quality: .p1080)
        #expect(download.stage == .waiting)

        download.update(from: try job(#"{"id":"a1","state":"queued"}"#))
        #expect(download.stage == .onMac(.queued) && download.jobID == "a1")
        download.update(
            from: try job(
                #"""
                {"id":"a1","state":"downloading","progress":0.5,"speed":2000000,"video":{"title":"Reef VR180","channel":"C",
                "duration":60,"published":"20260101","chapters":[{"start":0,"end":60,"title":"All"}],
                "segments":[{"start":1,"end":9,"category":"sponsor"}]}}
                """#))
        #expect(download.progress == 0.5 && download.video?.title == "Reef VR180")
        download.update(from: try job(#"{"id":"a1","state":"ready","media":{"bytes":1000,"width":4096,"height":2048,"hdr":false}}"#))
        #expect(download.stage == .copying)
        download.copied(250)
        #expect(download.progress == 0.25)

        let item = download.savedVideo(byteCount: 1000)
        #expect(item.id == download.id && item.title == "Reef VR180" && item.resumeTime == 12)
        #expect(item.layout == VideoLayout(eyes: .sideBySide, shape: .dome180))
        #expect(item.skipSegments == [SkipSegment(start: 1, end: 9, category: .sponsor)])
    }

    @Test func whatTheMacSawBeatsTheTitle() throws {
        var download = PendingDownload(link: YouTubeLink(videoID: "dQw4w9WgXcQ")!, quality: .p4320)
        download.update(
            from: try job(
                #"""
                {"id":"a1","state":"ready","video":{"title":"Reef VR180","chapters":[],"segments":[]},
                "media":{"bytes":1000,"width":4320,"height":4320,"layout":{"eyes":"topBottom","shape":"sphere360"}}}
                """#))
        #expect(download.savedVideo(byteCount: 1000).layout == VideoLayout(eyes: .topBottom, shape: .sphere360))
    }

    @Test func survivesBeingSaved() throws {
        var download = PendingDownload(link: YouTubeLink(videoID: "dQw4w9WgXcQ")!, quality: .p2160)
        download.update(from: try job(#"{"id":"a1","state":"converting","progress":0.1}"#))
        #expect(try JSONDecoder().decode(PendingDownload.self, from: JSONEncoder().encode(download)) == download)
    }

    @Test func failuresCanBeRetried() throws {
        var download = PendingDownload(link: YouTubeLink(videoID: "dQw4w9WgXcQ")!, quality: .p1080)
        download.update(from: try job(#"{"id":"a1","state":"failed","error":"Video unavailable"}"#))
        #expect(download.stage == .failed("Video unavailable") && download.isFailed)
        download.restart()
        #expect(download.stage == .waiting && download.jobID == nil)
    }
}

/// Runs the real companion, with a stand-in for yt-dlp, and talks to it the way the app does.
@Suite(.enabled(if: Companion.isAvailable, "needs python3 and ffmpeg"), .serialized)
struct CompanionClientTests {
    @Test func pairsAndDownloads() async throws {
        let companion = try Companion()
        defer { companion.stop() }
        var client = CompanionClient(address: companion.address)
        #expect(try await client.hello() == "Test Mac")

        let link = YouTubeLink(videoID: "ordinaryvid")!
        let request = CompanionClient.JobRequest(link: link, quality: .p1080, playsAV1: true, captions: "en", wantsSegments: true)
        await #expect(throws: CompanionError.notPaired) { try await client.start(request) }
        await #expect(throws: CompanionError.wrongCode) { try await client.pair(code: "999999", device: "Test") }
        client.token = try await client.pair(code: "123456", device: "Test")

        var download = PendingDownload(link: link, quality: .p1080)
        download.update(from: try await client.start(request))
        while case .onMac = download.stage {
            try await Task.sleep(for: .milliseconds(50))
            download.update(from: try await client.job(download.jobID!))
        }
        #expect(download.stage == .copying)

        let (media, _) = try await URLSession.shared.data(for: client.mediaRequest(for: download.jobID!))
        #expect(Int64(media.count) == download.media?.bytes)
        #expect(try await client.thumbnail(for: download.jobID!).starts(with: [0xFF, 0xD8]))
        #expect(download.savedVideo(byteCount: 1).title == "A test video")

        try await client.remove(download.jobID!)
        await #expect(throws: CompanionError.jobMissing) { try await client.job(download.jobID!) }
    }

    @Test func passesOnWhyADownloadFailed() async throws {
        let companion = try Companion()
        defer { companion.stop() }
        var client = CompanionClient(address: companion.address)
        client.token = try await client.pair(code: "123456", device: "Test")
        let request = CompanionClient.JobRequest(
            link: YouTubeLink(videoID: "unavailable")!, quality: .p720, playsAV1: false, captions: nil, wantsSegments: false)
        var job = try await client.start(request)
        while job.state != .failed {
            try await Task.sleep(for: .milliseconds(50))
            job = try await client.job(job.id)
        }
        #expect(job.error == "Video unavailable. This video is private")
    }

    @Test func noticesWhenTheMacIsGone() async throws {
        let companion = try Companion()
        companion.stop()
        await #expect(throws: CompanionError.unreachable) {
            try await CompanionClient(address: companion.address).hello()
        }
    }
}

private struct Companion {
    let address: URL
    private let process = Process()

    static let script = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../companion/tests/serve_for_tests.py").standardizedFileURL

    static var isAvailable: Bool {
        let folders = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        return ["python3", "ffmpeg"].allSatisfy { tool in
            folders.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(tool)") }
        }
    }

    init() throws {
        let output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3", "-B", Self.script.path]
        process.standardOutput = output
        try process.run()
        // "listening on 12345"
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let port = try #require(line.split(whereSeparator: \.isWhitespace).last.flatMap { Int($0) })
        address = URL(string: "http://127.0.0.1:\(port)")!
    }

    func stop() {
        // Test threads block the gentler signals, and the companion inherits that.
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
    }
}
