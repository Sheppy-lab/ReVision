import Foundation
import ReVisionCore
import VideoToolbox

/// Sees each saved video through from link to library.
@Observable
final class DownloadCenter {
    private(set) var downloads: [PendingDownload]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let mac: MacConnection
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let transfers: TransferSession
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var workers: [PendingDownload.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var thumbnails: [PendingDownload.ID: Data] = [:]

    init(library: Library, mac: MacConnection, preferences: Preferences, file: URL, transfers: TransferSession = TransferSession()) {
        self.library = library
        self.mac = mac
        self.preferences = preferences
        self.transfers = transfers
        self.file = file
        let saved = try? JSONDecoder().decode([PendingDownload].self, from: Data(contentsOf: file))
        downloads = saved ?? []
        transfers.onEvent = { [weak self] id, event in self?.handle(event, for: id) }
        // Before anything waits for the Mac, which may be far away by now.
        if downloads.contains(where: { $0.stage == .copying }) { transfers.reconnect() }
        downloads.forEach { work(on: $0.id) }
    }

    /// Queues a video. If the Mac can't be reached yet, it starts once it can.
    func save(_ link: YouTubeLink, quality: VideoQuality? = nil) {
        guard !isSaving(link) else { return }
        downloads.filter { $0.link.videoID == link.videoID }.forEach(finish)  // asking again replaces a failed try
        let download = PendingDownload(link: link, quality: quality ?? preferences.quality)
        downloads.insert(download, at: 0)
        writeToDisk()
        work(on: download.id)
    }

    func isSaving(_ link: YouTubeLink) -> Bool {
        downloads.contains { $0.link.videoID == link.videoID && !$0.isFailed }
    }

    func isSaved(_ link: YouTubeLink) -> Bool {
        library.items.contains { $0.videoID == link.videoID }
    }

    func retry(_ id: PendingDownload.ID) {
        change(id) { $0.restart() }
        work(on: id)
    }

    func cancel(_ id: PendingDownload.ID) {
        guard let download = self[id] else { return }
        finish(download)
    }

    // MARK: Working through one video

    private func work(on id: PendingDownload.ID) {
        workers[id]?.cancel()
        workers[id] = Task { [weak self] in
            while !Task.isCancelled, let pause = await self?.takeNextStep(for: id) {
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// Does whatever comes next, and returns how long to wait before looking again, or nil when there's
    /// nothing more to do from here.
    private func takeNextStep(for id: PendingDownload.ID) async -> Duration? {
        guard let download = self[id] else { return nil }
        guard let client = mac.client else { return .seconds(2) }
        do {
            switch download.stage {
            case .waiting:
                let job = try await start(download, with: client)
                change(id) { $0.update(from: job) }
            case .onMac:
                guard let jobID = download.jobID else { throw CompanionError.jobMissing }
                let job = try await client.job(jobID)
                change(id) { $0.update(from: job) }
            case .copying:
                guard let jobID = download.jobID, let bytes = download.media?.bytes else { throw CompanionError.jobMissing }
                let thumbnail = try? await client.thumbnail(for: jobID)
                let isCopying = await transfers.isCopying(id)  // since an earlier launch
                try Task.checkCancellation()
                thumbnails[id] = thumbnail
                if !isCopying {
                    try checkSpace(for: bytes)
                    transfers.copy(id, with: client.mediaRequest(for: jobID))
                }
                return nil  // the transfer session reports from here on
            case .failed:
                return nil
            }
            mac.isReachable = true
        } catch CompanionError.unreachable {
            mac.isReachable = false
            return .seconds(4)
        } catch CompanionError.jobMissing {
            change(id) { $0.restart() }
        } catch CompanionError.notPaired {
            // The Mac lost its list of headsets. Settings then offers to pair again, after which this carries on.
            if mac.client?.token == client.token { mac.forget() }
            return .seconds(2)
        } catch CompanionError.refused(let message) {
            change(id) { $0.fail(message) }
        } catch is CancellationError {
            return nil
        } catch {
            change(id) { $0.fail(error.localizedDescription) }
        }
        return .seconds(1)
    }

    /// Asks the Mac for a video. If the download is cancelled meanwhile, this still waits for the answer, because
    /// that's what it takes to tell the Mac to stop.
    private func start(_ download: PendingDownload, with client: CompanionClient) async throws -> CompanionJob {
        let request = request(for: download)
        let job = try await Task { try await client.start(request) }.value
        guard self[download.id] != nil else {
            try? await Task { try await client.remove(job.id) }.value
            throw CancellationError()
        }
        return job
    }

    private func request(for download: PendingDownload) -> CompanionClient.JobRequest {
        CompanionClient.JobRequest(
            link: download.link, quality: download.quality,
            // Newer headsets play AV1 themselves, which spares the Mac a long conversion.
            playsAV1: VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1),
            captions: preferences.savesCaptions ? Locale.current.language.languageCode?.identifier : nil,
            wantsSegments: !preferences.skipping.isEmpty)
    }

    private func checkSpace(for bytes: Int64) throws {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free < bytes + 200_000_000 else { return }
        let needed = bytes.formatted(.byteCount(style: .file))
        throw CompanionError.refused("This video needs \(needed), and your Vision Pro doesn't have that much free.")
    }

    private func handle(_ event: TransferSession.Event, for id: PendingDownload.ID) {
        guard let download = self[id] else { return }
        switch event {
        case .progress(let bytes):
            change(id) { $0.copied(bytes) }
        case .failed(let message):
            change(id) { $0.fail(message) }
        case .finished(let file):
            do {
                let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                let item = download.savedVideo(byteCount: Int64(bytes))
                try library.add(item, movingMediaFrom: file, thumbnail: thumbnails[id])
                finish(download)
            } catch {
                change(id) { $0.fail("The video arrived but couldn't be stored. \(error.localizedDescription)") }
            }
        }
    }

    // MARK: Bookkeeping

    private subscript(id: PendingDownload.ID) -> PendingDownload? {
        downloads.first { $0.id == id }
    }

    private func change(_ id: PendingDownload.ID, _ change: (inout PendingDownload) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        let before = downloads[index]
        change(&downloads[index])
        // Progress ticks aren't worth a write each; everything else is needed to pick up again later.
        if before.stage != downloads[index].stage || before.jobID != downloads[index].jobID { writeToDisk() }
    }

    /// Takes a download off the list, whether it's done or no longer wanted, and tidies up after it.
    private func finish(_ download: PendingDownload) {
        workers.removeValue(forKey: download.id)?.cancel()
        thumbnails[download.id] = nil
        downloads.removeAll { $0.id == download.id }
        writeToDisk()
        Task {
            await transfers.cancel(download.id)
            if let jobID = download.jobID { try? await mac.client?.remove(jobID) }  // the Mac can delete its copy
        }
    }

    private func writeToDisk() {
        do {
            try JSONEncoder().encode(downloads).write(to: file, options: .atomic)
        } catch {
            logger.error("Couldn't write down what's being saved: \(error)")
        }
    }
}
