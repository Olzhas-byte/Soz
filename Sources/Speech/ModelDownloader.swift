import CryptoKit
import Foundation
import FactoryCore

/// Downloads one large file with progress. iOS does the work, so it goes on while Soz is in the background,
/// waits when the connection is lost and continues from the same place after a stop.
final class ModelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum Failure: Error {
        case badResponse
        case corrupted
        case noSpace
    }

    /// One per model kind for the whole life of the app: iOS allows one session with the same identifier.
    static let speech = ModelDownloader(id: "speech")
    static let tasks = ModelDownloader(id: "tasks")

    private struct Job {
        let destination: URL
        let expectedBytes: Int64
        let onProgress: @Sendable (Double) -> Void
        var continuation: CheckedContinuation<Void, Error>?
        var taskID: Int?
        var lastReport = Date.distantPast
    }

    private let id: String
    private let log = FactoryCore.Log(category: "download")
    private let lock = NSLock()
    private var job: Job?

    /// Created only after `job` is set: a file finished without the app is handed over at once and needs its place.
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.olzhasbyte.soz.download.\(id)")
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    private init(id: String) {
        self.id = id
    }

    /// True when iOS closed the app in the middle of a download.
    var isUnfinished: Bool {
        UserDefaults.standard.bool(forKey: unfinishedKey)
    }

    private var unfinishedKey: String { "unfinishedDownload." + id }

    private var resumeFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(id + ".resume")
    }

    func download(
        from url: URL,
        to destination: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try Self.checkSpace(for: expectedBytes)
        lock.withLock {
            job = Job(destination: destination, expectedBytes: expectedBytes, onProgress: onProgress)
        }
        let wasUnfinished = isUnfinished
        UserDefaults.standard.set(true, forKey: unfinishedKey)
        defer { UserDefaults.standard.set(false, forKey: unfinishedKey) }

        let tasks = await session.allTasks
        if wasUnfinished {
            // iOS now reports what happened while the app was closed.
            try await Task.sleep(for: .seconds(1))
        }
        if Self.size(of: destination) == expectedBytes { return }

        // One session holds one kind of model, and the checksum tells if it is the right one.
        if let running = tasks.first(where: { $0.state == .running }) {
            try await wait(for: running)
            return
        }
        if let data = try? Data(contentsOf: resumeFile) {
            // Used once: if it is stale, the next attempt starts from the beginning.
            try? FileManager.default.removeItem(at: resumeFile)
            do {
                try await wait(for: session.downloadTask(withResumeData: data))
                return
            } catch Failure.badResponse {
                // The server no longer accepts the old link.
            }
        }
        try await wait(for: session.downloadTask(with: url))
    }

    /// Stops the download. The next one continues from the same place.
    func cancel() {
        guard let taskID = lock.withLock({ job?.taskID }) else { return }
        session.getAllTasks { [self] tasks in
            guard let task = tasks.first(where: { $0.taskIdentifier == taskID }) as? URLSessionDownloadTask else { return }
            task.cancel { data in
                if let data {
                    try? data.write(to: self.resumeFile)
                }
                self.finish(.failure(CancellationError()))
            }
        }
    }

    private func wait(for task: URLSessionTask) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let isDone = lock.withLock { () -> Bool in
                job?.taskID = task.taskIdentifier
                job?.continuation = continuation
                guard let job else { return false }
                return Self.size(of: job.destination) == job.expectedBytes
            }
            if isDone {
                finish(.success(()))
            } else {
                task.resume()
            }
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            let continuation = job?.continuation
            job?.continuation = nil
            return continuation
        }
        pending?.resume(with: result)
    }

    private func isCurrent(_ task: URLSessionTask) -> Bool {
        lock.withLock { job?.taskID == task.taskIdentifier }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        // The screen does not need every packet.
        let current = lock.withLock { () -> Job? in
            guard let job, Date().timeIntervalSince(job.lastReport) > 0.3 else { return nil }
            self.job?.lastReport = Date()
            return job
        }
        guard let current else { return }
        current.onProgress(min(1, Double(totalBytesWritten) / Double(current.expectedBytes)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let job = lock.withLock({ job }) else { return }
        // 206 is the rest of a file that was started before.
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode
        guard status == 200 || status == 206 else {
            if isCurrent(downloadTask) { finish(.failure(Failure.badResponse)) }
            return
        }
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: job.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: job.destination.path) {
                try manager.removeItem(at: job.destination)
            }
            try manager.moveItem(at: location, to: job.destination)
            if isCurrent(downloadTask) { finish(.success(())) }
        } catch {
            if isCurrent(downloadTask) { finish(.failure(error)) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        log.error("\(id): \(error as NSError)")
        if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? data.write(to: resumeFile)
        }
        if isCurrent(task) { finish(.failure(error)) }
    }

    /// The whole file is there; whether it is the right one, only the checksum tells.
    static func isComplete(_ url: URL, bytes: Int64) -> Bool {
        size(of: url) == bytes
    }

    private static func size(of url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    /// Fails at once instead of at the end of a long download.
    static func checkSpace(for bytes: Int64, reserve: Int64 = 200_000_000) throws {
        let values = try? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return }
        if free < bytes + reserve { throw Failure.noSpace }
    }

    private static var noSpaceMessage: String {
        String(localized: "Not enough free space on this iPhone. Free up some space and try again.")
    }

    /// What to tell the person when the download did not work.
    static func message(for error: Error) -> String {
        if case Failure.noSpace = error {
            return noSpaceMessage
        }
        let system = error as NSError
        if system.domain == NSCocoaErrorDomain, system.code == NSFileWriteOutOfSpaceError {
            return noSpaceMessage
        }
        if system.domain == NSPOSIXErrorDomain, system.code == Int(ENOSPC) {
            return noSpaceMessage
        }
        if case Failure.corrupted = error {
            return String(localized: "The model was downloaded with an error. Try downloading it again.")
        }
        return String(localized: "Could not download the model. Check the internet connection and try again.")
    }

    /// SHA-256 of a file, read in pieces so a large model does not fill memory.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
