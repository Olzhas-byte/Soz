import AVFoundation
import Foundation

/// Records the microphone into an .m4a file in `Recording.directory`.
@MainActor
final class AudioRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// Recent input levels, 0...1, newest last. Drives the waveform.
    @Published private(set) var levels: [Float] = []
    @Published var permissionDenied = false

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var fileName: String?

    private let maxLevels = 48

    /// Asks for microphone access if needed and starts recording.
    func start() async -> Bool {
        guard !isRecording else { return true }
        guard await AVAudioApplication.requestRecordPermission() else {
            permissionDenied = true
            return false
        }

        #if DEBUG
        if let voice = Self.voiceFile {
            startPlayingBack(voice)
            return true
        }
        #endif

        let name = "\(UUID().uuidString).m4a"
        let url = Recording.directory.appendingPathComponent(name)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)

            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else { return false }

            self.recorder = recorder
            fileName = name
            elapsed = 0
            levels = []
            isRecording = true

            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                }
            }
            return true
        } catch {
            return false
        }
    }

    #if DEBUG
    /// `-voice <path>`: a file stands in for the microphone, which build machines do not have.
    private static var voiceFile: URL? {
        guard let path = UserDefaults.standard.string(forKey: "voice"), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func startPlayingBack(_ voice: URL) {
        let started = Date()
        elapsed = 0
        levels = []
        isRecording = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.elapsed = Date().timeIntervalSince(started)
                self.levels = (self.levels + [Float.random(in: 0.1...0.8)]).suffix(self.maxLevels)
            }
        }
    }

    private func stopPlayingBack(_ voice: URL) -> (fileName: String, duration: TimeInterval)? {
        guard isRecording else { return nil }
        let duration = elapsed
        let name = "\(UUID().uuidString).m4a"
        try? FileManager.default.copyItem(at: voice, to: Recording.directory.appendingPathComponent(name))
        reset()
        return duration >= 0.5 ? (name, duration) : nil
    }

    func setDemo(elapsed: TimeInterval, levels: [Float]) {
        self.elapsed = elapsed
        self.levels = levels
    }
    #endif

    /// Stops and returns the saved file, or nil when nothing usable was recorded.
    func stop() -> (fileName: String, duration: TimeInterval)? {
        #if DEBUG
        if let voice = Self.voiceFile { return stopPlayingBack(voice) }
        #endif
        guard let recorder, let fileName else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        reset()
        guard duration >= 0.5 else {
            try? FileManager.default.removeItem(at: Recording.directory.appendingPathComponent(fileName))
            return nil
        }
        return (fileName, duration)
    }

    /// Stops and deletes the file.
    func cancel() {
        #if DEBUG
        if Self.voiceFile != nil { return reset() }
        #endif
        guard let recorder else { return }
        recorder.stop()
        recorder.deleteRecording()
        reset()
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        fileName = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func tick() {
        guard let recorder, recorder.isRecording else { return }
        elapsed = recorder.currentTime
        recorder.updateMeters()
        let decibels = recorder.averagePower(forChannel: 0)
        let level = max(0, min(1, (decibels + 50) / 50))
        levels.append(level)
        if levels.count > maxLevels {
            levels.removeFirst(levels.count - maxLevels)
        }
    }
}
