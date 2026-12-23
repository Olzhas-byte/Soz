import Foundation
import SwiftData

enum TranscriptionStatus: String {
    case waiting
    case transcribing
    case done
    case failed
}

/// One voice note: the audio file on disk plus its transcript.
@Model
final class Recording {
    var createdAt: Date
    var duration: TimeInterval
    var fileName: String
    var transcript: String
    var statusRaw: String
    /// Default values let recordings made before version 1.1 open without a migration plan.
    var taskStatusRaw: String = "none"
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.recording) var tasks: [TaskItem] = []

    /// `date` is when the person began to speak: "tomorrow" counts from there.
    init(fileName: String, duration: TimeInterval, date: Date = Date()) {
        self.createdAt = date
        self.duration = duration
        self.fileName = fileName
        self.transcript = ""
        self.statusRaw = TranscriptionStatus.waiting.rawValue
    }

    var status: TranscriptionStatus {
        get { TranscriptionStatus(rawValue: statusRaw) ?? .waiting }
        set { statusRaw = newValue.rawValue }
    }

    var taskStatus: TaskSearchStatus {
        get { TaskSearchStatus(rawValue: taskStatusRaw) ?? .none }
        set { taskStatusRaw = newValue.rawValue }
    }

    var fileURL: URL {
        Recording.directory.appendingPathComponent(fileName)
    }

    /// What the question about deleting says.
    var deletionText: String {
        String(localized: "The sound and the text will be deleted for good.")
            + (tasks.isEmpty ? "" : " " + String(localized: "Tasks found in it will stay."))
    }

    /// Folder with all audio files; created on first use.
    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Recordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }
}

extension String {
    /// For search: "отчет" finds "отчёт".
    func matches(_ query: String) -> Bool {
        func plain(_ text: String) -> String {
            text.lowercased().replacingOccurrences(of: "ё", with: "е")
        }
        return plain(self).contains(plain(query))
    }
}

extension TimeInterval {
    /// "1:05" or "1:02:03".
    var clockString: String {
        let total = Int(self.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
