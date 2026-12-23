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
    /// How much of a long recording in work is done, 0...1. Nil for a short one: it takes a single step.
    @Published private(set) var progress: Double?
    @Published private(set) var isTranscribing = false

    private var runner: Runner?
    private var isInstalling = false
    /// The model is out of memory for a while to make room for the task model.
    @Published private var isParked = false
    /// Bytes of each file of the model that is being downloaded.
    private var received: [String: Int64] = [:]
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
        Foreground.watch()
        Connection.watch()
    }

    /// Model conversions stay in the temporary folder
    /// when iOS closes the app; nothing there is needed at launch.
    private static func clearTemporaryFiles() {
        let manager = FileManager.default
        let items = (try? manager.contentsOfDirectory(at: manager.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        // Files of URLSession may belong to a download that will go on.
        for item in items where !item.lastPathComponent.hasPrefix("CFNetworkDownload") {
            try? manager.removeItem(at: item)
        }
    }

    /// Deletes every downloaded model except the listed ones.
    private static func removeModels(except kept: [SpeechModel]) {
        for model in SpeechModel.allCases where !kept.contains(model) {
            try? FileManager.default.removeItem(at: location(of: model))
        }
    }

    /// "Transcribing… 40%. Keep Soz open.": only for long recordings.
    var transcribingText: String {
        guard let progress else { return String(localized: "Transcribing…") }
        return String(localized: "Transcribing…") + " \(Int(progress * 100))%. " + String(localized: "Keep Soz open.")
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
        requiredModel == installedModel || Self.files(of: requiredModel).allSatisfy(ModelDownloader.isComplete)
    }

    /// Something to delete, even if the model does not start.
    var hasModelFiles: Bool {
        installedModel != nil || isRequiredModelDownloaded
    }

    /// The installed model knows only English, and that is no longer enough.
    var needsBetterModel: Bool {
        installedModel == .baseEnglish && requiredModel != .baseEnglish
    }

    private var downloadedMegabytes: Int64 {
        Self.files(of: requiredModel).reduce(0) { $0 + ModelDownloader.received($1) } / 1_000_000
    }

    /// Stopped or broken off, and there is something to continue from.
    var isPartlyDownloaded: Bool {
        downloadedMegabytes >= 5 && !isRequiredModelDownloaded
    }

    /// "Download · 465 MB", or what is left to do.
    var downloadText: String {
        if isRequiredModelDownloaded { return String(localized: "Try again") }
        let megabytes = downloadedMegabytes
        if megabytes >= 5 { return String(localized: "Continue the download") + " · \(megabytes) / " + requiredModel.sizeText }
        return String(localized: "Download") + " · " + requiredModel.sizeText
    }

    var languageNames: String {
        SpeechLanguage.allCases.filter(languages.contains).map(\.title).joined(separator: ", ")
    }

    var languagesSummary: String {
        if case .downloading(let fraction) = state {
            return languageNames + " · " + String(localized: "Downloading…") + " \(Int(fraction * 100))%"
        }
        if let installedModel {
            if needsBetterModel {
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
        state = .downloading(startDownload(of: model))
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

    /// Not while the model works, for recordings or for tasks found in them.
    var canRemove: Bool {
        !isBusy && !isTranscribing && !isParked
    }

    /// Frees the space of the model. Recordings and their text stay.
    func remove() {
        guard canRemove, !isInstalling else { return }
        runner = nil
        isReady = false
        installedModel = nil
        defaults.removeObject(forKey: Self.installedModelKey)
        state = .idle
        Self.removeModels(except: [])
    }

    func cancelDownload() {
        ModelDownloader.speech.cancel()
        ModelDownloader.speechSecond.cancel()
    }

    /// Picks up a download that went on, or stopped, while the app was closed.
    func continueDownload() async {
        guard defaults.bool(forKey: Self.unfinishedInstallKey) else { return }
        if installedModel == nil, defaults.string(forKey: Self.loadingModelKey) != nil {
            // Closed while a downloaded model was starting. Once can be the person, twice in a row would be a crash loop.
            defaults.removeObject(forKey: Self.loadingModelKey)
            let count = defaults.integer(forKey: Self.interruptedLoadsKey) + 1
            defaults.set(count < 2 ? count : 0, forKey: Self.interruptedLoadsKey)
            if count >= 2 {
                defaults.removeObject(forKey: Self.unfinishedInstallKey)
                state = .failed(String(localized: "The model did not start last time: this iPhone may be short of memory. Close other apps and try again."))
                return
            }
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
        defer {
            isTranscribing = false
            progress = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }
        let language = languages.count == 1 ? languages.first?.rawValue : nil

        while !isInstalling || state != .loading, let next = fetchAll(in: context).first(where: { $0.status == .waiting }) {
            // GigaAM works on the graphics chip, which is not given in the background.
            let needsForeground = installedModel?.isGiga == true
            if needsForeground, !Foreground.isNow { return false }
            guard let runner = await workingRunner(), let engine = installedModel?.rawValue else { return true }
            guard !next.isDeleted, next.modelContext != nil, next.status == .waiting else { continue }

            next.status = .transcribing
            try? context.save()
            let url = next.fileURL
            let partFile = Self.partFile(for: next)
            let start = Self.part(in: partFile, engine: engine)
            progress = next.duration > 300 ? start.fraction : nil
            // A long one takes minutes, and iOS stops the work when the screen goes dark.
            UIApplication.shared.isIdleTimerDisabled = next.duration > 300
            let departures = Foreground.departures

            do {
                let text = try await Self.transcribe(runner, url: url, language: language, after: start) { [weak self] part in
                    if needsForeground { try Foreground.check(since: departures) }
                    guard let self, !next.isDeleted, next.modelContext != nil else { return false }
                    if part.fraction < 1 {
                        // On disk: hours of a meeting must not start over because iOS closed the app.
                        try? JSONEncoder().encode(part).write(to: partFile, options: .atomic)
                        self.defaults.removeObject(forKey: Self.crashesKey)
                        self.progress = part.fraction
                    }
                    return true
                }
                try? FileManager.default.removeItem(at: partFile)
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
                    try? FileManager.default.removeItem(at: partFile)
                    continue
                }
                // An engine that has failed once may fail ever after.
                self.runner = nil
                // iOS takes the graphics chip away from apps in the background; try again on return.
                if UIApplication.shared.applicationState != .active {
                    next.status = .waiting
                    try? context.save()
                    return false
                }
                if error is Foreground.Left {
                    // Already back.
                    next.status = .waiting
                } else {
                    // What is ready is better than nothing.
                    if next.transcript.isEmpty { next.transcript = Self.part(in: partFile, engine: engine).texts.joined(separator: " ") }
                    next.status = .failed
                }
            }
            try? context.save()
        }
        return true
    }

    /// The loaded engine; loads it again if it was put away or has failed.
    private func workingRunner() async -> Runner? {
        if let runner { return runner }
        guard let model = installedModel else { return nil }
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
        return runner
    }

    // MARK: - What is ready of long recordings

    private static func partFile(for recording: Recording) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Parts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Without the extension: it changes when the sound is moved from .aac to .m4a.
        return folder.appendingPathComponent(recording.fileURL.deletingPathExtension().lastPathComponent + ".json")
    }

    /// Text made by another model does not count.
    private static func part(in file: URL, engine: String) -> Part {
        guard let data = try? Data(contentsOf: file), let part = try? JSONDecoder().decode(Part.self, from: data), part.engine == engine else {
            return Part(engine: engine)
        }
        return part
    }

    /// "Transcribe again" starts from the beginning.
    func forgetPart(of recording: Recording) {
        try? FileManager.default.removeItem(at: Self.partFile(for: recording))
    }

    private func fetchAll(in context: ModelContext) -> [Recording] {
        let descriptor = FetchDescriptor<Recording>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    // MARK: - Download

    /// Counts what is already here. Returns its share.
    private func startDownload(of model: SpeechModel) -> Double {
        received = Dictionary(uniqueKeysWithValues: Self.files(of: model).map { ($0.key, ModelDownloader.received($0)) })
        return downloadedShare(of: model)
    }

    private func downloadedShare(of model: SpeechModel) -> Double {
        let total = Self.files(of: model).reduce(0) { $0 + $1.bytes }
        return min(1, Double(received.values.reduce(0, +)) / Double(max(total, 1)))
    }

    private func updateDownload(of file: ModelFile, _ fraction: Double, model: SpeechModel) {
        guard case .downloading = state else { return }
        received[file.key] = Int64(fraction * Double(file.bytes))
        state = .downloading(downloadedShare(of: model))
    }

    private func download(_ model: SpeechModel) async throws -> URL {
        let files = Self.files(of: model)
        try ModelDownloader.checkSpace(for: files.reduce(0) { $0 + $1.bytes - ModelDownloader.received($1) })
        let report: @Sendable (ModelFile, Double) -> Void = { [weak self] file, fraction in
            Task { @MainActor in
                self?.updateDownload(of: file, fraction, model: model)
            }
        }
        try await Self.fetch(files, report: report)
        state = .loading
        try await Self.verify(files)
        return Self.location(of: model)
    }

    /// The two largest files go through iOS and do not need the app; the rest take seconds.
    private nonisolated static func fetch(_ files: [ModelFile], report: @escaping @Sendable (ModelFile, Double) -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (file, downloader) in zip(files, [ModelDownloader.speech, ModelDownloader.speechSecond]) {
                group.addTask {
                    try await downloader.download(file) { report(file, $0) }
                    report(file, 1)
                }
            }
            group.addTask {
                for file in files.dropFirst(2) {
                    try await ModelDownloader.fetch(file)
                    report(file, 1)
                }
            }
            // The first failure, or a stop, ends the others too.
            for try await _ in group {}
        }
    }

    private nonisolated static func verify(_ files: [ModelFile]) async throws {
        for file in files { try ModelDownloader.verify(file) }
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

    /// What is already transcribed of one recording.
    struct Part: Codable, Sendable {
        /// The model that made the text.
        var engine = ""
        var texts: [String] = []
        /// In samples at 16 kHz.
        var position = 0
        var fraction: Double = 0
    }

    /// Goes through the recording in pieces of about five minutes. `onPart` answers whether to go on,
    /// or throws if the piece cannot be trusted.
    private nonisolated static func transcribe(
        _ runner: Runner,
        url: URL,
        language: String?,
        after start: Part = Part(),
        onPart: @MainActor (Part) throws -> Bool = { _ in true }
    ) async throws -> String {
        let pieces = try AudioPieces(url: url, from: start.position)
        var part = start
        while let samples = try pieces.next() {
            let text = try await transcribe(runner, samples: samples, language: language)
            if !text.isEmpty { part.texts.append(text) }
            part.position = pieces.position
            part.fraction = min(1, Double(pieces.position) / Double(max(pieces.total, 1)))
            guard try await onPart(part) else { throw CancellationError() }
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
        try await fetch(files(of: .giga)) { _, _ in }
        try await verify(files(of: .giga))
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

    /// Everything the model needs, the biggest file first.
    private static func files(of model: SpeechModel) -> [ModelFile] {
        if model.isGiga {
            return [ModelFile(url: SpeechModel.gigaURL, destination: location(of: model), bytes: SpeechModel.gigaBytes, sha256: SpeechModel.gigaSHA256)]
        }
        return WhisperFiles.files(of: model, in: modelsBase.appendingPathComponent("models", isDirectory: true))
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
