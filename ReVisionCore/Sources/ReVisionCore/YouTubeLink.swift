import Foundation

/// A YouTube video, however it was linked to.
public struct YouTubeLink: Hashable, Codable, Sendable {
    /// The 11-character ID that every form of YouTube link carries.
    public let videoID: String
    /// Where the link asks playback to start, in seconds.
    public let startTime: Double?

    public init?(videoID: String, startTime: Double? = nil) {
        guard Self.isVideoID(videoID) else { return nil }
        self.videoID = videoID
        self.startTime = startTime
    }

    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), let host = parts.host?.lowercased() else {
            return nil
        }
        let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        let path = parts.path.split(separator: "/").map(String.init)

        let id: String?
        switch host {
        case "youtu.be":
            id = path.first
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "www.youtube-nocookie.com":
            switch path.first {
            case "watch": id = query["v"]
            case "shorts", "live", "embed", "v": id = path.dropFirst().first
            default: id = nil
            }
        default:
            id = nil
        }
        guard let id else { return nil }
        self.init(videoID: id, startTime: (query["t"] ?? query["start"]).flatMap(Self.seconds))
    }

    /// Finds the first YouTube link in a piece of text, such as a message someone copied.
    public init?(text: String) {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>\"'()[]"))
        for word in text.components(separatedBy: separators) where word.lowercased().contains("youtu") {
            let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?…"))  // it may end the sentence
            let address = word.contains("://") ? word : "https://" + word
            if let url = URL(string: address), let link = YouTubeLink(url: url) {
                self = link
                return
            }
        }
        return nil
    }

    public var watchURL: URL {
        URL(string: "https://www.youtube.com/watch?v=\(videoID)")!
    }

    static func isVideoID(_ text: String) -> Bool {
        text.utf8.count == 11
            && text.utf8.allSatisfy { byte in
                switch byte {
                case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                    UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
                    true
                default: false
                }
            }
    }

    /// Reads "90", "90s", "1m30s" and "1h2m3s".
    static func seconds(_ text: String) -> Double? {
        if let plain = Double(text), plain.isFinite, plain >= 0 { return plain }
        var total = 0.0
        var digits = ""
        for character in text.lowercased() {
            if character.isASCII, character.isNumber {
                digits.append(character)
                continue
            }
            guard let value = Double(digits), let scale = ["h": 3600.0, "m": 60, "s": 1][character] else { return nil }
            total += value * scale
            digits = ""
        }
        return digits.isEmpty && !text.isEmpty ? total : nil
    }
}
