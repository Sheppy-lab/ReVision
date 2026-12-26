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
    public func load() -> [LibraryItem] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "item.json")),
                let item = try? JSONDecoder().decode(LibraryItem.self, from: data),
                FileManager.default.fileExists(atPath: mediaURL(for: item).path)
            else { return nil }
            return item
        }
        .sorted { $0.addedAt > $1.addedAt }
    }

    /// Moves a finished file into the library.
    public func add(_ item: LibraryItem, movingMediaFrom source: URL, thumbnail: Data?) throws {
        let folder = folder(for: item.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let destination = mediaURL(for: item)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: source, to: destination)
            try thumbnail?.write(to: thumbnailURL(for: item.id))
            try save(item)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    public func save(_ item: LibraryItem) throws {
        try JSONEncoder().encode(item).write(to: folder(for: item.id).appending(path: "item.json"), options: .atomic)
    }

    public func delete(_ id: LibraryItem.ID) throws {
        try FileManager.default.removeItem(at: folder(for: id))
    }

    public func mediaURL(for item: LibraryItem) -> URL {
        folder(for: item.id).appending(path: item.fileName)
    }

    public func thumbnailURL(for id: LibraryItem.ID) -> URL {
        folder(for: id).appending(path: "thumbnail.jpg")
    }

    private func folder(for id: LibraryItem.ID) -> URL {
        root.appending(path: id.uuidString)
    }
}
