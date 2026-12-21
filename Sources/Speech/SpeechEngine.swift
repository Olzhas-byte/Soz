import Foundation
import SwiftData
import WhisperKit
import FactoryAnalytics
import FactoryCore

/// Owns the on-device Whisper model: language choice, download, loading and
/// the queue that turns waiting recordings into text.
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

    private var whisper: WhisperBox?
    private var isTranscribing = false
    private let supportedModels: Set<String>
    private let defaults = UserDefaults.standard
    private let log = FactoryCore.Log(category: "speech")

    private static let languagesKey = "speechLanguages"
    private static let installedModelKey = "installedSpeechModel"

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
    }

    var isBusy: Bool {
        switch state {
        case .downloading, .loading: return true
        case .idle, .failed: return false
        }
    }

    /// The model the current language choice needs on this device.
    var requiredModel: SpeechModel {
        SpeechModel.best(for: languages, supported: supportedModels)
    }

    var languagesSummary: String {
        let names = SpeechLanguage.allCases.filter(languages.contains).map(\.title).joined(separator: ", ")
        if let installedModel {
            return names + " · " + installedModel.sizeText
        }
        return names + " · " + String(localized: "model is not downloaded")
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
        guard whisper == nil, !isBusy, let model = installedModel else { return }
        let folder = Self.folder(for: model)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            installedModel = nil
            defaults.removeObject(forKey: Self.installedModelKey)
            return
        }
        do {
            try await load(folder: folder)
        } catch {
            log.error("load failed: \(error.localizedDescription)")
            state = .failed(String(localized: "Could not load the model. Try downloading it again."))
        }
    }

    /// Downloads and loads the model for the chosen languages, then removes the previous one.
    func install() async {
        guard !isBusy, !languages.isEmpty else { return }
        let model = requiredModel
        let previous = installedModel
        state = .downloading(0)
        do {
            let folder = try await WhisperKit.download(
                variant: model.rawValue,
                downloadBase: Self.modelsBase,
                progressCallback: { [weak self] progress in
                    let fraction = progress.fractionCompleted
                    Task { @MainActor in
                        self?.updateDownload(fraction)
                    }
                }
            )
            try await load(folder: folder)
            installedModel = model
            defaults.set(model.rawValue, forKey: Self.installedModelKey)
            if let previous, previous != model {
                try? FileManager.default.removeItem(at: Self.folder(for: previous))
            }
            Analytics.shared.track("model_installed", properties: ["model": model.rawValue])
        } catch {
            log.error("install failed: \(error.localizedDescription)")
            state = .failed(String(localized: "Could not download the model. Check the internet connection and try again."))
        }
    }

    /// Transcribes every waiting recording, oldest first. Safe to call repeatedly.
    func transcribePending(in context: ModelContext) async {
        guard let whisper, !isTranscribing else { return }
        isTranscribing = true
        defer { isTranscribing = false }

        let language = languages.count == 1 ? languages.first?.rawValue : nil

        // Anything left "transcribing" was interrupted by the app closing.
        for recording in fetchAll(in: context) where recording.status == .transcribing {
            recording.status = .waiting
        }

        while let next = fetchAll(in: context).first(where: { $0.status == .waiting }) {
            next.status = .transcribing
            try? context.save()
            let path = next.fileURL.path

            do {
                let text = try await Self.transcribe(whisper, path: path, language: language)
                guard !next.isDeleted else { continue }
                next.transcript = text
                next.status = .done
                Analytics.shared.track("transcription_finished")
            } catch {
                log.error("transcription failed: \(error.localizedDescription)")
                guard !next.isDeleted else { continue }
                next.status = .failed
            }
            try? context.save()
        }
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

    private func load(folder: URL) async throws {
        state = .loading
        do {
            whisper = try await Self.makeWhisper(folderPath: folder.path, base: Self.modelsBase)
            isReady = true
            state = .idle
        } catch {
            state = .idle
            throw error
        }
    }

    // MARK: - Work off the main actor

    /// WhisperKit is not Sendable; it is only ever used from one transcription at a time.
    private final class WhisperBox: @unchecked Sendable {
        let kit: WhisperKit
        init(kit: WhisperKit) {
            self.kit = kit
        }
    }

    private nonisolated static func makeWhisper(folderPath: String, base: URL) async throws -> WhisperBox {
        let config = WhisperKitConfig(
            downloadBase: base,
            modelFolder: folderPath,
            verbose: false,
            logLevel: .error,
            prewarm: true,
            load: true,
            download: false
        )
        return WhisperBox(kit: try await WhisperKit(config))
    }

    private nonisolated static func transcribe(_ box: WhisperBox, path: String, language: String?) async throws -> String {
        let options = DecodingOptions(
            language: language,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            chunkingStrategy: .vad
        )
        let results = try await box.kit.transcribe(audioPath: path, decodeOptions: options)
        return results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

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

    private static func folder(for model: SpeechModel) -> URL {
        modelsBase
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("argmaxinc", isDirectory: true)
            .appendingPathComponent("whisperkit-coreml", isDirectory: true)
            .appendingPathComponent(model.rawValue, isDirectory: true)
    }
}
