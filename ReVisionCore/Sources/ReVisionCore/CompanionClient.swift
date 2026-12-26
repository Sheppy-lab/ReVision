import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The sharpest picture to ask for. Smaller is quicker to fetch and takes less space.
public enum VideoQuality: Int, Codable, CaseIterable, Sendable {
    case p720 = 720
    case p1080 = 1080
    case p1440 = 1440
    case p2160 = 2160
    case p4320 = 4320
}

/// A download as the Mac describes it.
public struct CompanionJob: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case queued, preparing, downloading, converting, ready, failed
    }

    public struct Video: Codable, Equatable, Sendable {
        public var title: String
        public var channel: String?
        public var duration: Double?
        public var chapters: [Chapter]
        public var segments: [SkipSegment]
    }

    public struct Media: Codable, Equatable, Sendable {
        public var bytes: Int64
        public var width: Int?
        public var height: Int?
        /// How a 180° or 360° picture is packed, or nil if YouTube didn't say it's one.
        public var layout: VideoLayout?
    }

    public var id: String
    public var state: State
    public var progress: Double?
    /// Bytes per second.
    public var speed: Double?
    public var error: String?
    public var video: Video?
    public var media: Media?
}

public enum CompanionError: Error, Equatable {
    /// Nothing answered: the Mac is asleep, on another network, or not running the companion.
    case unreachable
    case notPaired
    case wrongCode
    /// The Mac no longer knows about this download.
    case jobMissing
    case refused(String)
}

/// Talks to the ReVision Companion on a Mac.
public struct CompanionClient: Sendable {
    public struct JobRequest: Codable, Sendable {
        var videoID: String
        var maxHeight: VideoQuality
        var playsAV1: Bool
        var captions: String?
        var wantsSegments: Bool

        /// - Parameters:
        ///   - playsAV1: Whether this headset decodes AV1 itself, which spares the Mac a conversion.
        ///   - captions: A language code such as "en", or nil for no captions.
        ///   - wantsSegments: Whether to look up which parts are sponsor reads.
        public init(link: YouTubeLink, quality: VideoQuality, playsAV1: Bool, captions: String?, wantsSegments: Bool) {
            self.videoID = link.videoID
            self.maxHeight = quality
            self.playsAV1 = playsAV1
            self.captions = captions
            self.wantsSegments = wantsSegments
        }

        enum CodingKeys: String, CodingKey {
            case videoID = "video_id"
            case maxHeight = "max_height"
            case playsAV1 = "plays_av1"
            case captions
            case wantsSegments = "wants_segments"
        }
    }

    public var address: URL
    public var token: String?

    public init(address: URL, token: String? = nil) {
        self.address = address
        self.token = token
    }

    /// Checks that a companion is there, and returns the Mac's name.
    public func hello() async throws -> String {
        struct Reply: Decodable { var name: String }
        return try await send("GET", "hello", as: Reply.self).name
    }

    /// Exchanges the code shown on the Mac for a token.
    public func pair(code: String, device: String) async throws -> String {
        struct Reply: Decodable { var token: String }
        return try await send("POST", "pair", body: ["code": code, "device": device], as: Reply.self).token
    }

    public func start(_ request: JobRequest) async throws -> CompanionJob {
        try await send("POST", "jobs", body: request, as: CompanionJob.self)
    }

    public func job(_ id: String) async throws -> CompanionJob {
        try await send("GET", "jobs/\(id)", as: CompanionJob.self)
    }

    /// Stops a download, or tells the Mac it can delete its copy.
    public func remove(_ id: String) async throws {
        _ = try await data(for: request("DELETE", "jobs/\(id)"))
    }

    public func thumbnail(for id: String) async throws -> Data {
        try await data(for: request("GET", "jobs/\(id)/thumbnail"))
    }

    /// The request that fetches the finished video. It's big, so the caller hands it to a background session.
    public func mediaRequest(for id: String) -> URLRequest {
        request("GET", "jobs/\(id)/media")
    }

    // MARK: Plumbing

    private func send<Reply: Decodable>(_ method: String, _ path: String, as type: Reply.Type) async throws -> Reply {
        try decode(type, from: await data(for: request(method, path)))
    }

    private func send<Reply: Decodable>(
        _ method: String, _ path: String, body: some Encodable, as type: Reply.Type
    ) async throws -> Reply {
        var request = request(method, path)
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try decode(type, from: await data(for: request))
    }

    private func decode<Reply: Decodable>(_ type: Reply.Type, from data: Data) throws -> Reply {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CompanionError.refused("The Mac sent something this version of ReVision doesn't understand.")
        }
    }

    private func request(_ method: String, _ path: String) -> URLRequest {
        var request = URLRequest(url: address.appending(path: "v1/\(path)"), timeoutInterval: 15)
        request.httpMethod = method
        // Not "Authorization": URLSession reserves that name and may drop it.
        request.setValue(token, forHTTPHeaderField: "X-ReVision-Token")
        return request
    }

    private func data(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CompanionError.unreachable
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }

        struct Failure: Decodable { var error: String; var message: String }
        let failure = try? JSONDecoder().decode(Failure.self, from: data)
        switch failure?.error {
        case "not_paired": throw CompanionError.notPaired
        case "wrong_code": throw CompanionError.wrongCode
        case "no_such_job": throw CompanionError.jobMissing
        default: throw CompanionError.refused(failure?.message ?? "The Mac answered with an error (\(status)).")
        }
    }
}
