import Foundation
import Testing

@testable import ReVisionCore

struct YouTubeLinkTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "https://m.youtube.com/watch?app=desktop&v=dQw4w9WgXcQ&list=PL123",
        "http://youtube.com/watch?v=dQw4w9WgXcQ#comments",
        "https://youtu.be/dQw4w9WgXcQ?si=AbCdEf",
        "https://www.youtube.com/shorts/dQw4w9WgXcQ",
        "https://www.youtube.com/live/dQw4w9WgXcQ?feature=share",
        "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
        "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
    ])
    func readsEveryKindOfLink(address: String) throws {
        let url = try #require(URL(string: address))
        let link = try #require(YouTubeLink(url: url))
        #expect(link.videoID == "dQw4w9WgXcQ")
        #expect(link.watchURL.absoluteString == "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    }

    @Test(arguments: [
        "https://www.youtube.com/", "https://www.youtube.com/@someone", "https://www.youtube.com/playlist?list=PL123",
        "https://www.youtube.com/watch?v=short", "https://vimeo.com/123456789",
        "https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ", "https://evil.example/youtu.be/dQw4w9WgXcQ",
    ])
    func ignoresEverythingElse(address: String) throws {
        #expect(YouTubeLink(url: try #require(URL(string: address))) == nil)
    }

    @Test func findsLinksInText() {
        #expect(YouTubeLink(text: "watch this!! (https://youtu.be/dQw4w9WgXcQ?t=43) so good")?.startTime == 43)
        #expect(YouTubeLink(text: "youtube.com/watch?v=dQw4w9WgXcQ")?.videoID == "dQw4w9WgXcQ")
        #expect(YouTubeLink(text: "You have to see https://youtu.be/dQw4w9WgXcQ.")?.videoID == "dQw4w9WgXcQ")
        #expect(YouTubeLink(text: "youtu.be/dQw4w9WgXcQ?t=1m30s!")?.startTime == 90)
        #expect(YouTubeLink(text: "youtu.be/nope then https://youtu.be/dQw4w9WgXcQ")?.videoID == "dQw4w9WgXcQ")
        #expect(YouTubeLink(text: "hello-world") == nil)  // eleven characters, but not a link
        #expect(YouTubeLink(text: "") == nil)
    }

    @Test(arguments: [("90", 90.0), ("90s", 90), ("1m30s", 90), ("1h2m3s", 3723), ("0", 0)] as [(String, Double)])
    func readsStartTimes(text: String, seconds: Double) {
        #expect(YouTubeLink.seconds(text) == seconds)
    }

    @Test(arguments: ["", "abc", "1x", "-5", "nan", "inf", "1m30"])
    func rejectsNonsenseStartTimes(text: String) {
        #expect(YouTubeLink.seconds(text) == nil)
    }
}
