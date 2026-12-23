import Foundation
import SwiftData
import TranscribeCpp
import UIKit
import WhisperKit
import FactoryAnalytics
import FactoryCore

/// Owns the on-device speech model: language choice, download, loading and
/// the queue that turns waiting recordings into text.
/// Two engines sit behind it: GigaAM through transcribe.cpp and Whisper through WhisperKit.
@MainActor
final class SpeechEngine: ObservableObject {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case loading
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isReady = false
    @Published private(set) var languages: Set<SpeechLanguage>
    @Published private(set) var installedModel: SpeechModel?
    /// How much of the recording in work is done, 0...1. Only long ones take several steps.
    @Published private(set) var progress: Double = 0

    private var runner: Runner?
    private var isTranscribing = false
    private var isInstalling = false
    /// The model is out of memory for a while to make room for the task model.
    private var isParked = false
    /// Text of long recordings that iOS interrupted, to go on from the same place.
    private var parts: [PersistentIdentifier: Part] = [:]
    private let supportedModels: Set<String>
    private let defaults = UserDefaults.standard
    private let log = FactoryCore.Log(category: "speech")

    private static let languagesKey = "speechLanguages"
    private static let installedModelKey = "installedSpeechModel"
    /// Set while a model is loading. Still set at the next launch means iOS closed the app mid-load.
    private static let loadingModelKey = "loadingSpeechModel"
    private static let interruptedLoadsKey = "interruptedModelLoads"
    /// Set from the tap on "Download" until the model works. Still set at launch means that iOS or the person closed the app.
    private static let unfinishedInstallKey = "unfinishedSpeechInstall"

    init() {
        supportedModels = Set(WhisperKit.recommendedModels().supported)
        let defaults = UserDefaults.standard

        if let saved = defaults.stringArray(forKey: Self.languagesKey) {
            languages = Set(saved.compactMap(SpeechLanguage.init(rawValue:)))
        } else {
            let preferred = Locale.preferredLanguages.map { String($0.prefix(2)) }
            let guessed = Set(preferred.compactMap(SpeechLanguage.init(rawValue:)))
            languages = guessed.isEmpty ? [.english] : guessed
        }
        installedModel = defaults.string(forKey: Self.installedModelKey).flatMap(SpeechModel.init(rawValue:))
        Self.clearTemporaryFiles()
    }

    /// Half-finished downloads and model conversions stay in the temporary folder
    /// when iOS closes the app; nothing there is needed at launch.
    private static func clearTemporaryFiles() {
        let manager = FileManager.default
        let items = (try? manager.contentsOfDirectory(at: manager.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        for item in items {
            try? manager.removeItem(at: item)
        }
    }

    /// Deletes every downloaded model except the listed ones.
    private static func removeModels(except kept: [SpeechModel]) {
        for model in SpeechModel.allCases where !kept.contains(model) {
            try? FileManager.default.removeItem(at: location(of: model))
        }
    }

    /// "Transcribing… 40%": the share only for long recordings, short ones take one step.
    var transcribingText: String {
        String(localized: "Transcribing…") + (progress > 0 && progress < 1 ? " \(Int(progress * 100))%" : "")
    }

    var isBusy: Bool {
        switch state {
        case .downloading, .loading: return true
        case .idle, .failed: return false
        }
    }

    /// The model the chosen languages need on this device.
    var requiredModel: SpeechModel {
        SpeechModel.best(for: languages, supported: supportedModels)
    }

    /// Nothing to download, only to start.
    var isRequiredModelDownloaded: Bool {
        let model = requiredModel
        return model == installedModel
            || (model.isGiga && ModelDownloader.isComplete(Self.location(of: model), bytes: SpeechModel.gigaBytes))
    }

    var languageNames: String {
        SpeechLanguage.allCases.filter(languages.contains).map(\.title).joined(separator: ", ")
    }

    var languagesSummary: String {
        if let installedModel {
            if !languages.isEmpty, installedModel != requiredModel {
                return languageNames + " · " + String(localized: "another model is needed:") + " " + requiredModel.sizeText
            }
            return languageNames + " · " + installedModel.sizeText
        }
        return languageNames + " · " + String(localized: "model is not downloaded")
    }

    func toggle(_ language: SpeechLanguage) {
        if languages.contains(language) {
            languages.remove(language)
        } else {
            languages.insert(language)
        }
        defaults.set(languages.map(\.rawValue), forKey: Self.languagesKey)
    }

    /// Loads the already installed model at launch. Does nothing when there is none.
    func prepare() async {
        guard runner == nil, !isParked, !isBusy, let model = installedModel else { return }
        let location = Self.location(of: model)
        guard FileManager.default.fileExists(atPath: location.path) else {
            installedModel = nil
            defaults.removeObject(forKey: Self.installedModelKey)
            return
        }

        let interrupted = defaults.string(forKey: Self.loadingModelKey)
        defaults.removeObject(forKey: Self.loadingModelKey)
        let interruptedMessage = String(localized: "The model did not start last time: this iPhone may be short of memory. Close other apps and try again.")
        if interrupted == model.rawValue {
            // Once can be the user closing the app; twice in a row would be a crash loop.
            let count = defaults.integer(forKey: Self.interruptedLoadsKey) + 1
            defaults.set(count, forKey: Self.interruptedLoadsKey)
            if count >= 2 {
                defaults.set(0, forKey: Self.interruptedLoadsKey)
                state = .failed(interruptedMessage)
                return
            }
        }

        do {
            try await load(model, at: location)
            if let interrupted, interrupted != model.rawValue {
                // Switching to another model was cut short; the previous one still works.
                defaults.removeObject(forKey: Self.unfinishedInstallKey)
                state = .failed(interruptedMessage)
            }
        } catch {
            log.error("load failed: \(error.localizedDescription)")
            state = .failed(String(localized: "Could not load the model. Try downloading it again."))
        }
    }

    /// Downloads and loads the model for the current choices, then removes the previous one.
    func install() async {
        guard !isBusy, !isInstalling, !languages.isEmpty else { return }
        isInstalling = true
        defer { isInstalling = false }
        let model = requiredModel
        state = .downloading(0)
        defaults.set(true, forKey: Self.unfinishedInstallKey)
        defer { defaults.removeObject(forKey: Self.unfinishedInstallKey) }
        do {
            // Free the space of models left behind by an interrupted switch.
            Self.removeModels(except: [model, installedModel].compactMap { $0 })
            let location = try await download(model)
            // Two large models do not fit in memory together: let the current
            // recording finish, then unload the old model before loading the new one.
            state = .loading
            while isTranscribing || isParked {
                try await Task.sleep(for: .milliseconds(200))
            }
            runner = nil
            isReady = false
            do {
                try await load(model, at: location)
            } catch {
                throw LoadFailure()
            }
            installedModel = model
            defaults.set(model.rawValue, forKey: Self.installedModelKey)
            Self.removeModels(except: [model])
            Analytics.shared.track("model_installed", properties: ["model": model.rawValue])
        } catch {
            log.error("install failed: \((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)")
            let isCancelled = error is CancellationError
            // Back to the previous model, if there was one.
            state = .idle
            await prepare()
            if !isCancelled {
                state = .failed(error is LoadFailure
                    ? String(localized: "The model did not start: this iPhone may be short of memory. Close other apps and try again.")
                    : ModelDownloader.message(for: error))
            }
        }
    }

    private struct LoadFailure: Error {}

    /// Frees the space of the model. Recordings and their text stay.
    func remove() {
        guard !isBusy, !isTranscribing, !isInstalling, !isParked else { return }
        runner = nil
        isReady = false
        installedModel = nil
        defaults.removeObject(forKey: Self.installedModelKey)
        state = .idle
        Self.removeModels(except: [])
    }

    /// Whisper files come through WhisperKit, which can neither stop nor go on without the app.
    var canCancelDownload: Bool {
        if case .downloading = state { return requiredModel.isGiga }
        return false
    }

    func cancelDownload() {
        ModelDownloader.speech.cancel()
    }

    /// Picks up a download that went on, or stopped, while the app was closed.
    func continueDownload() async {
        guard defaults.bool(forKey: Self.unfinishedInstallKey) else { return }
        if installedModel == nil, defaults.string(forKey: Self.loadingModelKey) != nil {
            // Closed while a downloaded model was starting. If that was a crash, starting again by itself would be a loop.
            defaults.removeObject(forKey: Self.loadingModelKey)
            defaults.removeObject(forKey: Self.unfinishedInstallKey)
            state = .failed(String(localized: "The model did not start last time: this iPhone may be short of memory. Close other apps and try again."))
            return
        }
        await install()
    }

    /// Recordings that were in work when the app was closed wait for their turn again.
    func recoverInterrupted(in context: ModelContext) {
        guard !isTranscribing else { return }
        let stuck = fetchAll(in: context).filter { $0.status == .transcribing }
        guard !stuck.isEmpty else { return }
        var crashes = defaults.dictionary(forKey: Self.crashesKey) as? [String: Int] ?? [:]
        for recording in stuck {
            // The same recording again and again: it may be what closes the app, and the others wait behind it.
            let count = (crashes[recording.fileName] ?? 0) + 1
            crashes[recording.fileName] = count < 3 ? count : nil
            recording.status = count < 3 ? .waiting : .failed
        }
        defaults.set(crashes, forKey: Self.crashesKey)
        try? context.save()
    }

    /// How many times in a row the app was closed in the middle of each recording.
    private static let crashesKey = "interruptedTranscriptions"

    /// While a new model is being downloaded the installed one goes on working.
    private var canUseModel: Bool {
        if case .downloading = state { return true }
        return !isBusy || runner != nil
    }

    /// Something waits and can be transcribed now.
    func hasWork(in context: ModelContext) -> Bool {
        isReady && canUseModel && fetchAll(in: context).contains { $0.status == .waiting }
    }

    /// Frees the memory of the model. It loads again when the next recording needs it.
    /// False when a model is being loaded right now.
    func park() -> Bool {
        guard !isTranscribing, state != .loading else { return false }
        isParked = true
        // The small English model takes little memory and is slow to start again.
        if installedModel != .baseEnglish {
            runner = nil
        }
        return true
    }

    func unpark() {
        isParked = false
    }

    /// Transcribes every waiting recording, oldest first. Safe to call repeatedly.
    /// `onDone` runs for each finished one before it is saved.
    /// False when iOS stopped the work because the app is in the background.
    @discardableResult
    func transcribePending(in context: ModelContext, onDone: (Recording) -> Void = { _ in }) async -> Bool {
        guard isReady, !isTranscribing, !isParked, canUseModel else { return true }
        isTranscribing = true
        defer { isTranscribing = false }

        if runner == nil, let model = installedModel, hasWork(in: context) {
            do {
                if isInstalling {
                    // Quietly: the screen shows the progress of the download.
                    runner = try await Self.makeRunner(model, at: Self.location(of: model))
                } else {
                    try await load(model, at: Self.location(of: model))
                }
            } catch {
                log.error("reload failed: \(error.localizedDescription)")
                if !isInstalling {
                    isReady = false
                    state = .failed(String(localized: "Could not load the model. Try downloading it again."))
                }
            }
        }
        guard let runner else { return true }

        let language = languages.count == 1 ? languages.first?.rawValue : nil

        while !isInstalling || state != .loading, let next = fetchAll(in: context).first(where: { $0.status == .waiting }) {
            next.status = .transcribing
            progress = 0
            // A long one takes minutes, and iOS stops the work when the screen goes dark.
            if next.duration > 300 { UIApplication.shared.isIdleTimerDisabled = true }
            defer { if !isInstalling { UIApplication.shared.isIdleTimerDisabled = false } }
            try? context.save()
            let url = next.fileURL
            let id = next.persistentModelID

            do {
                let text = try await Self.transcribe(runner, url: url, language: language, after: parts[id] ?? Part()) { [weak self] part in
                    guard let self, !next.isDeleted, next.modelContext != nil else { return false }
                    self.parts[id] = part
                    self.progress = part.fraction
                    return true
                }
                parts[id] = nil
                guard !next.isDeleted, next.modelContext != nil else { continue }
                // A second try that hears nothing must not wipe the text of the first.
                if !text.isEmpty { next.transcript = text }
                next.status = .done
                defaults.removeObject(forKey: Self.crashesKey)
                onDone(next)
                Analytics.shared.track("transcription_finished")
            } catch {
                log.error("transcription failed: \(error.localizedDescription)")
                guard !next.isDeleted, next.modelContext != nil else {
                    parts[id] = nil
                    continue
                }
                // iOS takes the graphics chip away from apps in the background; try again on return.
                if UIApplication.shared.applicationState != .active {
                    next.status = .waiting
                    try? context.save()
                    return false
                }
                parts[id] = nil
                next.status = .failed
            }
            try? context.save()
        }
        return true
    }

    private func fetchAll(in context: ModelContext) -> [Recording] {
        let descriptor = FetchDescriptor<Recording>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    private func updateDownload(_ fraction: Double) {
        if case .downloading = state {
            state = .downloading(fraction)
        }
    }

    private func download(_ model: SpeechModel) async throws -> URL {
        if model.isGiga {
            let destination = Self.location(of: model)
            try await ModelDownloader.speech.download(
                from: SpeechModel.gigaURL,
                to: destination,
                expectedBytes: SpeechModel.gigaBytes
            ) { [weak self] fraction in
                Task { @MainActor in
                    self?.updateDownload(fraction)
                }
            }
            state = .loading
            let checksum = try await Self.checksum(of: destination)
            guard checksum == SpeechModel.gigaSHA256 else {
                try? FileManager.default.removeItem(at: destination)
                throw ModelDownloader.Failure.corrupted
            }
            return destination
        }
        return try await downloadWhisper(model)
    }

    /// WhisperKit downloads only while Soz is open, so the screen stays on. Finished files are kept
    /// between attempts, and a lost connection gets several of them.
    private func downloadWhisper(_ model: SpeechModel) async throws -> URL {
        try ModelDownloader.checkSpace(for: Int64(model.megabytes) * 1_000_000)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        var attempt = 1
        while true {
            do {
                return try await WhisperKit.download(
                    variant: model.rawValue,
                    downloadBase: Self.modelsBase,
                    progressCallback: { [weak self] progress in
                        let fraction = progress.fractionCompleted
                        Task { @MainActor in
                            self?.updateDownload(fraction)
                        }
                    }
                )
            } catch {
                guard attempt < 6 else { throw error }
                log.error("whisper download attempt \(attempt): \(error.localizedDescription)")
                attempt += 1
                try await Task.sleep(for: .seconds(10))
            }
        }
    }

    private func load(_ model: SpeechModel, at location: URL) async throws {
        state = .loading
        defaults.set(model.rawValue, forKey: Self.loadingModelKey)
        defer { defaults.removeObject(forKey: Self.loadingModelKey) }
        do {
            runner = try await Self.makeRunner(model, at: location)
            isReady = true
            state = .idle
            defaults.set(0, forKey: Self.interruptedLoadsKey)
        } catch {
            state = .idle
            throw error
        }
    }

    // MARK: - Work off the main actor

    /// A loaded engine. Neither is Sendable; each is only ever used by one transcription at a time.
    private final class Runner: @unchecked Sendable {
        enum Engine {
            case whisper(WhisperKit)
            case giga(TranscribeCpp.Model)
        }

        let engine: Engine
        init(_ engine: Engine) {
            self.engine = engine
        }
    }

    private static func makeRunner(_ model: SpeechModel, at location: URL) async throws -> Runner {
        if model.isGiga {
            return try await makeGiga(path: location.path)
        }
        return try await makeWhisper(folderPath: location.path, base: modelsBase)
    }

    private nonisolated static func makeWhisper(folderPath: String, base: URL) async throws -> Runner {
        let config = WhisperKitConfig(
            downloadBase: base,
            modelFolder: folderPath,
            verbose: false,
            logLevel: .error,
            prewarm: true,
            load: true,
            download: false
        )
        return Runner(.whisper(try await WhisperKit(config)))
    }

    private nonisolated static func makeGiga(path: String) async throws -> Runner {
        // The graphics chip first; plain processor if it cannot take the model.
        do {
            return Runner(.giga(try TranscribeCpp.Model(path: path, options: ModelOptions(backend: .auto))))
        } catch {
            return Runner(.giga(try TranscribeCpp.Model(path: path, options: ModelOptions(backend: .cpu))))
        }
    }

    private nonisolated static func checksum(of url: URL) async throws -> String {
        try ModelDownloader.sha256(of: url)
    }

    /// What is already transcribed of one recording.
    struct Part: Sendable {
        var texts: [String] = []
        /// In samples at 16 kHz.
        var position = 0
        var fraction: Double = 0
    }

    /// Goes through the recording in pieces of about five minutes. `onPart` answers whether to go on.
    private nonisolated static func transcribe(
        _ runner: Runner,
        url: URL,
        language: String?,
        after start: Part = Part(),
        onPart: @MainActor (Part) -> Bool = { _ in true }
    ) async throws -> String {
        let pieces = try AudioPieces(url: url, from: start.position)
        var part = start
        while let samples = try pieces.next() {
            let text = try await transcribe(runner, samples: samples, language: language)
            if !text.isEmpty { part.texts.append(text) }
            part.position = pieces.position
            part.fraction = min(1, Double(pieces.position) / Double(max(pieces.total, 1)))
            guard await onPart(part) else { throw CancellationError() }
        }
        return part.texts.joined(separator: " ")
    }

    private nonisolated static func transcribe(_ runner: Runner, samples: [Float], language: String?) async throws -> String {
        switch runner.engine {
        case .whisper(let kit):
            let options = DecodingOptions(
                language: language,
                detectLanguage: language == nil,
                skipSpecialTokens: true,
                chunkingStrategy: .vad
            )
            let results: [TranscriptionResult] = try await kit.transcribe(audioArray: samples, decodeOptions: options)
            return results
                .map(\.text)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .giga(let model):
            let session = try model.session()
            let transcript = try await session.run(samples, options: RunOptions(language: language))
            return transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    #if DEBUG
    /// Downloads GigaAM, transcribes one file and reports speed and memory. For the CI self-test.
    static func selfTest(audio: URL, language: String?) async throws -> String {
        let destination = location(of: .giga)
        try await ModelDownloader.speech.download(
            from: SpeechModel.gigaURL,
            to: destination,
            expectedBytes: SpeechModel.gigaBytes
        ) { _ in }
        guard try await checksum(of: destination) == SpeechModel.gigaSHA256 else {
            throw ModelDownloader.Failure.corrupted
        }
        let loadStart = Date()
        let runner = try await makeGiga(path: destination.path)
        let loaded = Date()
        let text = try await transcribe(runner, url: audio, language: language)
        let finished = Date()
        var backend = ""
        if case .giga(let model) = runner.engine { backend = model.backend }
        return String(
            format: "backend=%@ load=%.1fs run=%.1fs memory=%.0fMB text=%@",
            backend, loaded.timeIntervalSince(loadStart), finished.timeIntervalSince(loaded), memoryMegabytes(), text
        )
    }

    static func memoryMegabytes() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.ledger_phys_footprint_peak) / 1_048_576 : -1
    }
    #endif

    // MARK: - Files

    /// Models live in Application Support and are kept out of iCloud backups.
    private static var modelsBase: URL {
        var base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpeechModels", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? base.setResourceValues(values)
        }
        return base
    }

    /// A folder for Whisper models, a single file for GigaAM.
    private static func location(of model: SpeechModel) -> URL {
        if model.isGiga {
            return modelsBase
                .appendingPathComponent("gguf", isDirectory: true)
                .appendingPathComponent(model.rawValue + ".gguf")
        }
        return modelsBase
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("argmaxinc", isDirectory: true)
            .appendingPathComponent("whisperkit-coreml", isDirectory: true)
            .appendingPathComponent(model.rawValue, isDirectory: true)
    }
}
