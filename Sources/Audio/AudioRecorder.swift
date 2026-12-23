import AVFoundation
import Foundation
import UIKit
import FactoryCore

/// Records the microphone into a file in `Recording.directory`.
/// The file is .aac, because it can be read even if the app is closed in the middle; an .m4a cannot
/// (checked in experiments/recording). `AudioStorage` turns it into .m4a afterwards.
@MainActor
final class AudioRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// Recent input levels, 0...1, newest last. Drives the waveform.
    @Published private(set) var levels: [Float] = []
    @Published var permissionDenied = false
    /// A call or another app took the microphone. What was said before is kept.
    @Published private(set) var isInterrupted = false {
        didSet {
            guard isInterrupted != oldValue, isRecording else { return }
            banner.show(isInterrupted ? (isOutOfSpace ? .noSpace : .paused) : .recording, elapsed: elapsed)
            isInterrupted ? stayAwake() : fallAsleep()
        }
    }
    @Published var couldNotStart = false
    @Published var wasTooShort = false
    private(set) var isOutOfSpace = false
    /// The call is over, but iOS has not given the microphone back yet.
    private var isWaitingForMicrophone = false
    private var lastAttempt = Date.distantPast

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var fileName: String?
    private var startDate = Date()
    private var observers: [NSObjectProtocol] = []
    private let banner = RecordingBanner()
    private let log = FactoryCore.Log(category: "recorder")
    /// Some seconds after the microphone is gone: enough to go on by itself when a call is declined.
    private var extraTime = UIBackgroundTaskIdentifier.invalid

    private let maxLevels = 48

    init() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let hasBegun = raw == AVAudioSession.InterruptionType.began.rawValue
                Task { @MainActor in
                    guard let self, self.isRecording else { return }
                    if hasBegun {
                        self.isWaitingForMicrophone = false
                        self.isInterrupted = true
                    } else {
                        self.isWaitingForMicrophone = true
                        self.resume()
                    }
                }
            },
            // After a call iOS does not always say that it is over. Coming back to the app says enough.
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isInterrupted else { return }
                    self.resume()
                }
            },
        ]
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// "Go on" on the Lock Screen. When iOS keeps the microphone, the banner says what to do.
    func resumeFromLockScreen() async {
        resume()
        log.info("go on from the Lock Screen: \(isInterrupted ? "the microphone is busy" : "recording")")
        if isRecording, isInterrupted { banner.show(isOutOfSpace ? .noSpace : .stillBusy, elapsed: elapsed) }
        await banner.settle()
    }

    private func stayAwake() {
        guard extraTime == .invalid else { return }
        extraTime = UIApplication.shared.beginBackgroundTask(withName: "microphone") { [weak self] in
            MainActor.assumeIsolated { self?.fallAsleep() }
        }
    }

    private func fallAsleep() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
    }

    /// Goes on in the same file. Fails while a call still holds the microphone; then `isInterrupted` stays.
    func resume() {
        #if DEBUG
        if Self.voiceFile != nil {
            isInterrupted = false
            return
        }
        #endif
        guard isRecording, isInterrupted, let recorder else { return }
        lastAttempt = Date()
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            return
        }
        if recorder.record() {
            isWaitingForMicrophone = false
            isInterrupted = false
        }
    }

    /// Asks for microphone access if needed and starts recording.
    func start() async -> Bool {
        guard !isRecording else { return true }
        guard await AVAudioApplication.requestRecordPermission() else {
            permissionDenied = true
            return false
        }
        // A second tap may have started while the question was on screen.
        guard !isRecording else { return true }

        startDate = Date()
        // An hour takes about 15 MB; less than this and iOS would soon stop the recording.
        isOutOfSpace = (try? ModelDownloader.checkSpace(for: 30_000_000, reserve: 0)) == nil
        if isOutOfSpace {
            couldNotStart = true
            return false
        }

        #if DEBUG
        if let voice = Self.voiceFile {
            startPlayingBack(voice)
            return true
        }
        #endif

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

            guard let recorder = Self.begin("aac", settings) ?? Self.begin("m4a", settings) else {
                couldNotStart = true
                return false
            }

            self.recorder = recorder
            fileName = recorder.url.lastPathComponent
            elapsed = 0
            levels = []
            isRecording = true
            banner.show(.recording, elapsed: 0)

            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                }
            }
            return true
        } catch {
            // For example, during a call.
            couldNotStart = true
            return false
        }
    }

    private static func begin(_ type: String, _ settings: [String: Any]) -> AVAudioRecorder? {
        let url = Recording.directory.appendingPathComponent(UUID().uuidString + "." + type)
        guard let recorder = try? AVAudioRecorder(url: url, settings: settings) else { return nil }
        recorder.isMeteringEnabled = true
        if recorder.record() { return recorder }
        recorder.deleteRecording()
        return nil
    }

    #if DEBUG
    /// `-voice <path>`: a file stands in for the microphone, which build machines do not have.
    private static var voiceFile: URL? {
        guard let path = UserDefaults.standard.string(forKey: "voice"), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    private var interruption: TimeInterval = 0

    private func startPlayingBack(_ voice: URL) {
        let started = Date()
        elapsed = 0
        levels = []
        isRecording = true
        banner.show(.recording, elapsed: 0)
        // `-interrupt <seconds>`: a call takes the microphone. Build machines get no calls.
        interruption = UserDefaults.standard.double(forKey: "interrupt")
        // On disk from the first second, like a real recording.
        let name = UUID().uuidString + "." + voice.pathExtension
        try? FileManager.default.copyItem(at: voice, to: Recording.directory.appendingPathComponent(name))
        fileName = name
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording, !self.isInterrupted else { return }
                if self.interruption > 0, self.elapsed >= self.interruption {
                    self.interruption = 0
                    self.isInterrupted = true
                    return
                }
                self.elapsed = Date().timeIntervalSince(started)
                self.levels = (self.levels + [Float.random(in: 0.1...0.8)]).suffix(self.maxLevels)
            }
        }
    }

    private func stopPlayingBack() -> (fileName: String, duration: TimeInterval, date: Date)? {
        guard isRecording, let fileName else { return nil }
        let duration = elapsed
        reset()
        if duration >= 0.5 { return (fileName, duration, startDate) }
        try? FileManager.default.removeItem(at: Recording.directory.appendingPathComponent(fileName))
        return nil
    }

    func setDemo(elapsed: TimeInterval, levels: [Float]) {
        self.elapsed = elapsed
        self.levels = levels
    }
    #endif

    /// Stops and returns the saved file, or nil when nothing usable was recorded.
    func stop() -> (fileName: String, duration: TimeInterval, date: Date)? {
        #if DEBUG
        if Self.voiceFile != nil { return stopPlayingBack() }
        #endif
        guard let recorder, let fileName else { return nil }
        // The clock of a recorder that was interrupted reads zero; the last seen time is right.
        let duration = max(recorder.currentTime, elapsed)
        recorder.stop()
        reset()
        guard duration >= 0.5 else {
            try? FileManager.default.removeItem(at: Recording.directory.appendingPathComponent(fileName))
            // The message appears on the list, once the recording screen is gone.
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                wasTooShort = true
            }
            return nil
        }
        return (fileName, duration, startDate)
    }

    /// Stops and deletes the file.
    func cancel() {
        #if DEBUG
        if Self.voiceFile != nil {
            if let fileName { try? FileManager.default.removeItem(at: Recording.directory.appendingPathComponent(fileName)) }
            return reset()
        }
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
        isInterrupted = false
        isWaitingForMicrophone = false
        banner.hide()
        fallAsleep()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func tick() {
        guard let recorder else { return }
        guard recorder.isRecording else {
            if isInterrupted {
                if isWaitingForMicrophone, Date().timeIntervalSince(lastAttempt) > 3 { resume() }
                return
            }
            // Stopped by iOS without a word, for example when the storage is full.
            isOutOfSpace = (try? ModelDownloader.checkSpace(for: 5_000_000, reserve: 0)) == nil
            isInterrupted = true
            return
        }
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
