import AVFoundation
import SwiftData

/// Recordings whose sound is on disk but which are not in the list: the app was closed before "Stop".
enum LostRecordings {
    /// Files from this run may still be being written.
    private static let launch = Date()
    @MainActor private static var isDone = false

    /// Called at launch, so that `launch` is really the launch.
    static func markLaunch() {
        _ = launch
    }

    @MainActor
    static func restore(in context: ModelContext) async {
        guard !isDone, !Storage.isTemporary else { return }
        isDone = true
        #if DEBUG
        guard DemoMode.screen == nil else { return }
        #endif
        var recordings = (try? context.fetch(FetchDescriptor<Recording>())) ?? []
        // Without the extension: the same sound may lie there twice if the app was closed while changing the type.
        let known = Set(recordings.map { $0.fileURL.deletingPathExtension().lastPathComponent })
        for file in await find(except: known) {
            let recording = Recording(fileName: file.name, duration: file.duration, date: file.date)
            context.insert(recording)
            recordings.append(recording)
        }
        try? context.save()
        for recording in recordings where !recording.isDeleted {
            await AudioStorage.finish(recording, in: context)
        }
    }

    private struct File: Sendable {
        let name: String
        let date: Date
        let duration: TimeInterval
    }

    private nonisolated static func find(except known: Set<String>) async -> [File] {
        let keys: [URLResourceKey] = [.creationDateKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: Recording.directory, includingPropertiesForKeys: keys)) ?? []
        return items.compactMap { url in
            guard !known.contains(url.deletingPathExtension().lastPathComponent),
                  let date = try? url.resourceValues(forKeys: Set(keys)).creationDate, date < launch,
                  let file = try? AVAudioFile(forReading: url) else { return nil }
            let duration = Double(file.length) / file.processingFormat.sampleRate
            return duration >= 0.5 ? File(name: url.lastPathComponent, date: date, duration: duration) : nil
        }
    }
}
