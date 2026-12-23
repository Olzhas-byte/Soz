import CryptoKit
import Foundation
import FactoryCore

/// Downloads one large file with progress. iOS does the work, so it goes on while Soz is in the background,
/// waits when the connection is lost and continues from the same place after a stop.
final class ModelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum Failure: Error {
        case badResponse
        case corrupted
        /// How many bytes are missing.
        case noSpace(Int64)
    }

    /// Each lives as long as the app: iOS allows one session with the same identifier.
    static let speech = ModelDownloader(id: "speech")
    /// Whisper models have two large files. Both start at once, because iOS cannot start the second one without the app.
    static let speechSecond = ModelDownloader(id: "speechSecond")
    static let tasks = ModelDownloader(id: "tasks")

    private struct Job {
        let file: ModelFile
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

    private static func resumeFile(for file: ModelFile) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(file.key + ".resume")
    }

    // MARK: - What is already here

    private static func receivedKey(_ file: ModelFile) -> String { "downloaded." + file.key }

    /// Bytes that do not have to be downloaded again.
    static func received(_ file: ModelFile) -> Int64 {
        if isComplete(file) { return file.bytes }
        guard FileManager.default.fileExists(atPath: resumeFile(for: file).path)
            || [speech, speechSecond, tasks].contains(where: \.isUnfinished) else { return 0 }
        return min(file.bytes, Int64(UserDefaults.standard.integer(forKey: receivedKey(file))))
    }

    private static func setReceived(_ bytes: Int64, of file: ModelFile) {
        if bytes > 0 {
            UserDefaults.standard.set(Int(bytes), forKey: receivedKey(file))
        } else {
            UserDefaults.standard.removeObject(forKey: receivedKey(file))
        }
    }

    // MARK: - Download

    func download(_ file: ModelFile, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        lock.withLock {
            job = Job(file: file, onProgress: onProgress)
        }
        let wasUnfinished = isUnfinished
        UserDefaults.standard.set(true, forKey: unfinishedKey)
        defer { UserDefaults.standard.set(false, forKey: unfinishedKey) }

        let tasks = await session.allTasks
        if wasUnfinished, !Self.isComplete(file) {
            // iOS now reports what happened while the app was closed.
            try await Task.sleep(for: .seconds(1))
        }
        if Self.isComplete(file) { return }
        onProgress(Double(Self.received(file)) / Double(file.bytes))

        var running: URLSessionTask?
        for task in tasks {
            if task.state == .running, running == nil, Self.address(of: task) == file.url {
                running = task
            } else {
                // Left from another choice of languages.
                task.cancel()
            }
        }

        let resumeFile = Self.resumeFile(for: file)
        var failures = 0
        while true {
            do {
                if let task = running {
                    running = nil
                    try await wait(for: task)
                } else if let data = try? Data(contentsOf: resumeFile) {
                    // Used once: if it is stale, the next attempt starts from the beginning.
                    try Self.checkSpace(for: file.bytes - Self.received(file))
                    try? FileManager.default.removeItem(at: resumeFile)
                    try await wait(for: session.downloadTask(withResumeData: data))
                } else {
                    Self.setReceived(0, of: file)
                    try Self.checkSpace(for: file.bytes)
                    try await wait(for: session.downloadTask(with: file.url))
                }
                return
            } catch Failure.badResponse where failures < 2 {
                // The server no longer accepts the old link: ask for a new one.
                failures += 1
                try? FileManager.default.removeItem(at: resumeFile)
            }
        }
    }

    /// Stops the download. The next one continues from the same place.
    func cancel() {
        guard let (taskID, file) = lock.withLock({ job.flatMap { job in job.taskID.map { ($0, job.file) } } }) else { return }
        session.getAllTasks { [self] tasks in
            guard let task = tasks.first(where: { $0.taskIdentifier == taskID }) as? URLSessionDownloadTask else { return }
            task.cancel { data in
                if let data {
                    try? data.write(to: Self.resumeFile(for: file))
                } else {
                    Self.setReceived(0, of: file)
                }
                self.finish(.failure(CancellationError()))
            }
        }
    }

    private func wait(for task: URLSessionTask) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let isDone = lock.withLock { () -> Bool in
                    job?.taskID = task.taskIdentifier
                    job?.continuation = continuation
                    guard let job else { return false }
                    return Self.isComplete(job.file)
                }
                if isDone {
                    finish(.success(()))
                } else {
                    if task.taskDescription == nil { task.taskDescription = lock.withLock { job?.file.url.absoluteString } }
                    task.resume()
                    if Task.isCancelled { cancel() }
                }
            }
        } onCancel: {
            cancel()
        }
    }

    private static func address(of task: URLSessionTask) -> URL? {
        task.taskDescription.flatMap { URL(string: $0) } ?? task.originalRequest?.url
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
            guard let job, job.taskID == downloadTask.taskIdentifier, Date().timeIntervalSince(job.lastReport) > 0.3 else { return nil }
            self.job?.lastReport = Date()
            return job
        }
        guard let current else { return }
        Self.setReceived(totalBytesWritten, of: current.file)
        current.onProgress(min(1, Double(totalBytesWritten) / Double(current.file.bytes)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let file = lock.withLock({ job?.file }), Self.address(of: downloadTask) == file.url else { return }
        // The answer of a server that refuses is a "file" too, only a short one.
        guard Self.size(of: location) == file.bytes else {
            log.error("\(id): wrong size, status \((downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0)")
            if isCurrent(downloadTask) { finish(.failure(Failure.badResponse)) }
            return
        }
        do {
            try Self.move(location, to: file)
            if isCurrent(downloadTask) { finish(.success(())) }
        } catch {
            if isCurrent(downloadTask) { finish(.failure(error)) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let file = lock.withLock({ job?.file }), Self.address(of: task) == file.url else { return }
        log.error("\(id): \(error as NSError)")
        let isCancelled = (error as? URLError)?.code == .cancelled
        if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? data.write(to: Self.resumeFile(for: file))
        } else if !isCancelled {
            Self.setReceived(0, of: file)
        }
        if isCurrent(task) { finish(.failure(isCancelled ? CancellationError() : error)) }
    }

    /// Files too small for the trouble: a second or two each, while the app is open. Tries again until it is stopped.
    static func fetch(_ file: ModelFile) async throws {
        var refusals = 0
        while !isComplete(file) {
            do {
                let (location, _) = try await URLSession.shared.download(from: file.url)
                guard size(of: location) == file.bytes else { throw Failure.badResponse }
                try move(location, to: file)
            } catch Failure.badResponse where refusals < 5 {
                refusals += 1
            } catch is URLError {
                try Task.checkCancellation()
            }
            if !isComplete(file) { try await Task.sleep(for: .seconds(5)) }
        }
    }

    private static func move(_ location: URL, to file: ModelFile) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: file.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: file.destination.path) {
            try manager.removeItem(at: file.destination)
        }
        try manager.moveItem(at: location, to: file.destination)
        setReceived(0, of: file)
        try? manager.removeItem(at: resumeFile(for: file))
    }

    /// The whole file is there; whether it is the right one, only the checksum tells.
    static func isComplete(_ file: ModelFile) -> Bool {
        size(of: file.destination) == file.bytes
    }

    /// Throws away a file that is not what it must be.
    static func verify(_ file: ModelFile) throws {
        guard let expected = file.sha256 else { return }
        guard try sha256(of: file.destination) == expected else {
            try? FileManager.default.removeItem(at: file.destination)
            throw Failure.corrupted
        }
    }

    private static func size(of url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    /// Fails at once instead of at the end of a long download.
    static func checkSpace(for bytes: Int64, reserve: Int64 = 200_000_000) throws {
        let values = try? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard bytes > 0, let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return }
        if free < bytes + reserve { throw Failure.noSpace(bytes + reserve - free) }
    }

    private static var noSpaceMessage: String {
        String(localized: "Not enough free space on this iPhone. Free up some space and try again.")
    }

    /// What to tell the person when the download did not work.
    static func message(for error: Error) -> String {
        if case Failure.noSpace(let bytes) = error {
            let megabytes = Int((bytes + 999_999) / 1_000_000)
            return String(localized: "Not enough free space on this iPhone. Free up another \(megabytes) MB and try again.")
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
