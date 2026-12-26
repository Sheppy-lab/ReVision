import AVFoundation
import ReVisionCore
import UniformTypeIdentifiers

/// The videos on this headset.
@Observable
final class Library {
    private(set) var items: [SavedVideo]
    /// Goes up when a thumbnail is drawn after its video was added, so views know to look again.
    private(set) var thumbnailVersion = 0

    @ObservationIgnored private let store: LibraryStore

    init(store: LibraryStore) {
        self.store = store
        items = store.load()
    }

    var byteCount: Int64 {
        items.reduce(0) { $0 + $1.byteCount }
    }

    func mediaURL(for item: SavedVideo) -> URL { store.mediaURL(for: item) }
    func thumbnailURL(for item: SavedVideo) -> URL { store.thumbnailURL(for: item.id) }

    func add(_ item: SavedVideo, movingMediaFrom source: URL, thumbnail: Data?) throws {
        try store.add(item, movingMediaFrom: source, thumbnail: thumbnail)
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        if thumbnail == nil {
            Task {
                guard let data = await Thumbnail.make(for: mediaURL(for: item)) else { return }
                try? data.write(to: thumbnailURL(for: item))
                thumbnailVersion += 1
            }
        }
    }

    func update(_ id: SavedVideo.ID, _ change: (inout SavedVideo) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
        do {
            try store.save(items[index])
        } catch {
            logger.error("Couldn't save a video's details: \(error)")
        }
    }

    func delete(_ item: SavedVideo) {
        do {
            try store.delete(item.id)
        } catch {
            logger.error("Couldn't delete a video: \(error)")  // it'll be back at the next launch
        }
        items.removeAll { $0.id == item.id }
    }

    /// Copies in a video picked in Files.
    func importVideo(from source: URL) async throws {
        let video = try await ImportedVideo.prepare(source)
        try add(video.item, movingMediaFrom: video.copy, thumbnail: nil)
    }
}

/// A video from Files, copied into the app's own space and measured.
private nonisolated struct ImportedVideo: Sendable {
    struct NotPlayable: LocalizedError {
        var errorDescription: String? { "Vision Pro can't play this kind of video." }
    }

    var item: SavedVideo
    var copy: URL

    @concurrent
    static func prepare(_ source: URL) async throws -> ImportedVideo {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }

        let copy = URL.temporaryDirectory.appending(path: "\(UUID()).\(source.pathExtension)")
        try FileManager.default.copyItem(at: source, to: copy)
        do {
            let asset = AVURLAsset(url: copy)
            guard try await asset.load(.isPlayable), let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw NotPlayable()
            }
            // Phones store upright videos on their side, along with how to turn them.
            let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
            let picture = CGRect(origin: .zero, size: size).applying(transform)
            let duration = try await asset.load(.duration).seconds
            let title = source.deletingPathExtension().lastPathComponent
            let ownLayout = try await PlayableAsset.ownLayout(of: asset)
            let bytes = try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let item = SavedVideo(
                title: title, duration: duration, fileName: "video.\(source.pathExtension)", byteCount: Int64(bytes),
                width: Int(picture.width.rounded()), height: Int(picture.height.rounded()),
                layout: ownLayout == VideoLayout() ? VideoLayout(guessedFromTitle: title) : ownLayout)
            return ImportedVideo(item: item, copy: copy)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }
}

private nonisolated enum Thumbnail {
    /// Draws a frame from a little way into the video, past any black opening.
    @concurrent
    static func make(for video: URL) async -> Data? {
        let asset = AVURLAsset(url: video)
        guard let duration = try? await asset.load(.duration).seconds else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        let time = CMTime(seconds: min(duration / 10, 10), preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { return nil }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
