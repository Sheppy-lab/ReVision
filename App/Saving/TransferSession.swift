import Foundation

/// Copies finished videos from the Mac. The system carries on with a copy while ReVision isn't running.
final class TransferSession: NSObject {
    enum Event {
        case progress(bytes: Int64)
        /// The file disappears as soon as the handler returns, so it has to be moved right away.
        case finished(URL)
        case failed(String)
    }

    var onEvent: (UUID, Event) -> Void = { _, _ in }

    private let identifier: String
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.isDiscretionary = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    init(identifier: String = "com.sheppylab.ReVision.transfers") {
        self.identifier = identifier
    }

    /// Asks the system for anything that finished while ReVision wasn't running. It arrives through `onEvent`.
    func reconnect() {
        _ = session
    }

    /// Starts copying, unless a copy of the same video is still going from an earlier launch.
    func copy(_ id: UUID, with request: URLRequest) async {
        guard await task(for: id) == nil else { return }
        let task = session.downloadTask(with: request)
        task.taskDescription = id.uuidString
        task.resume()
    }

    func cancel(_ id: UUID) async {
        await task(for: id)?.cancel()
    }

    private func task(for id: UUID) async -> URLSessionTask? {
        await session.allTasks.first { $0.taskDescription == id.uuidString && $0.state == .running }
    }

    private nonisolated func report(_ event: Event, for task: URLSessionTask) {
        // The session's delegate queue is the main queue.
        MainActor.assumeIsolated {
            guard let id = task.taskDescription.flatMap(UUID.init) else { return }
            onEvent(id, event)
        }
    }
}

extension TransferSession: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        report(.progress(bytes: totalBytesWritten), for: downloadTask)
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) {
            report(.finished(location), for: downloadTask)
        } else {
            report(.failed("The Mac no longer has this video. Try again."), for: downloadTask)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, (error as? URLError)?.code != .cancelled else { return }
        report(.failed("The copy from your Mac was interrupted. \(error.localizedDescription)"), for: task)
    }
}
