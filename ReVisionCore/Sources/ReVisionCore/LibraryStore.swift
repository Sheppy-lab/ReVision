import Foundation

/// Keeps videos on disk, one folder each: the video, `thumbnail.jpg` and `item.json`.
///
/// There's no central index to fall out of step. What's in the folder is what's in the library.
public struct LibraryStore: Sendable {
    public let root: URL

    public init(root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var root = root
        #if !os(Linux)
            // These are big and easy to fetch again, so they don't belong in an iCloud backup.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? root.setResourceValues(values)
        #endif
        self.root = root
    }

    /// Everything in the library, newest first. Folders without readable details are ignored.
    public func load() -> [SavedVideo] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "item.json")),
                let item = try? JSONDecoder().decode(SavedVideo.self, from: data),
                FileManager.default.fileExists(atPath: mediaURL(for: item).path)
            else { return nil }
            return item
        }
        .sorted { $0.addedAt > $1.addedAt }
    }

    /// Moves a finished file into the library.
    ///
    /// The video goes in last. If the app is stopped halfway, that leaves a few small files behind instead of
    /// gigabytes that nothing knows about.
    public func add(_ item: SavedVideo, movingMediaFrom source: URL, thumbnail: Data?) throws {
        let folder = folder(for: item.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try thumbnail?.write(to: thumbnailURL(for: item.id))
            try save(item)
            let destination = mediaURL(for: item)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    public func save(_ item: SavedVideo) throws {
        try JSONEncoder().encode(item).write(to: folder(for: item.id).appending(path: "item.json"), options: .atomic)
    }

    public func delete(_ id: SavedVideo.ID) throws {
        try FileManager.default.removeItem(at: folder(for: id))
    }

    public func mediaURL(for item: SavedVideo) -> URL {
        folder(for: item.id).appending(path: item.fileName)
    }

    public func thumbnailURL(for id: SavedVideo.ID) -> URL {
        folder(for: id).appending(path: "thumbnail.jpg")
    }

    private func folder(for id: SavedVideo.ID) -> URL {
        root.appending(path: id.uuidString)
    }
}
