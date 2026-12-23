import AVFoundation
import SwiftData

/// Turns the .aac file of a finished recording into .m4a, which other apps open and players can rewind exactly.
/// The sound itself is copied as it is: hours take a second or two.
enum AudioStorage {
    @MainActor
    static func finish(_ recording: Recording, in context: ModelContext) async {
        let old = recording.fileURL
        guard old.pathExtension == "aac" else { return }
        let new = old.deletingPathExtension().appendingPathExtension("m4a")
        let isGood = await copy(old, to: new, expected: recording.duration)
        guard isGood, !recording.isDeleted, recording.modelContext != nil else {
            // The .aac works too.
            try? FileManager.default.removeItem(at: new)
            return
        }
        recording.fileName = new.lastPathComponent
        guard (try? context.save()) != nil else {
            recording.fileName = old.lastPathComponent
            return
        }
        try? FileManager.default.removeItem(at: old)
    }

    private nonisolated static func copy(_ old: URL, to new: URL, expected: TimeInterval) async -> Bool {
        try? FileManager.default.removeItem(at: new)
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: old), presetName: AVAssetExportPresetPassthrough) else { return false }
        session.outputURL = new
        session.outputFileType = .m4a
        await session.export()
        guard session.status == .completed, let file = try? AVAudioFile(forReading: new) else { return false }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        return duration > 0 && duration >= expected * 0.9 - 1
    }
}
