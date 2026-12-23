import Foundation

/// Languages the user can pick. The raw value is the language code both engines take.
enum SpeechLanguage: String, CaseIterable, Identifiable {
    case russian = "ru"
    case english = "en"
    case kazakh = "kk"

    var id: String { rawValue }

    /// Shown in its own language, so it needs no translation.
    var title: String {
        switch self {
        case .russian: return "Русский"
        case .english: return "English"
        case .kazakh: return "Қазақша"
        }
    }
}

/// Speech models the app can install.
/// Whisper raw values are folder names in `argmaxinc/whisperkit-coreml`;
/// the GigaAM raw value is the file name without `.gguf`.
enum SpeechModel: String, CaseIterable {
    case baseEnglish = "openai_whisper-base.en"
    case base = "openai_whisper-base"
    case small = "openai_whisper-small"
    case large = "openai_whisper-large-v3-v20240930_626MB"
    case giga = "gigaam-multilingual-v2-e2e-rnnt-Q4_K_M"

    /// GigaAM runs through transcribe.cpp, everything else through WhisperKit.
    var isGiga: Bool { self == .giga }

    /// Download size.
    var megabytes: Int {
        switch self {
        case .baseEnglish, .base: return 147
        case .small: return 487
        case .large: return 627
        case .giga: return 465
        }
    }

    var sizeText: String {
        "\(megabytes) " + String(localized: "MB")
    }

    var note: String {
        switch self {
        case .baseEnglish:
            return String(localized: "A small model for English only.")
        case .base:
            return String(localized: "A light model. This iPhone cannot run the more accurate one, so expect more mistakes.")
        case .small:
            return String(localized: "A lighter model. This iPhone cannot run the most accurate one, so expect some mistakes.")
        case .large:
            return String(localized: "The most accurate model. Wi-Fi is recommended.")
        case .giga:
            return String(localized: "GigaAM: the most accurate for Russian and Kazakh, adds punctuation. Wi-Fi is recommended.")
        }
    }

    /// Where the GigaAM file comes from and what it must be. Pinned to one revision, so it cannot change under the checksum.
    static let gigaURL = URL(string: "https://huggingface.co/handy-computer/gigaam-multilingual-v2-e2e-rnnt-gguf/resolve/900498822f139362454a97a487a9e9778ca57b01/gigaam-multilingual-v2-e2e-rnnt-Q4_K_M.gguf")!
    static let gigaBytes: Int64 = 465_101_952
    static let gigaSHA256 = "787de12c943d14c947376447260da75272e92a1ff3eb981203b3985fb82379b6"

    /// GigaAM is a large model; phones with less than 6 GB of memory stay on Whisper.
    static var deviceRunsGiga: Bool {
        #if DEBUG
        // `-smallMemory YES`: how the app works on a phone that cannot run it.
        if UserDefaults.standard.bool(forKey: "smallMemory") { return false }
        #endif
        return ProcessInfo.processInfo.physicalMemory >= 5_500_000_000
    }

    /// The model that fits the hardest of the chosen languages.
    /// `supported` is the list of Whisper model names this device can run.
    static func best(
        for languages: Set<SpeechLanguage>,
        supported: Set<String>,
        runsGiga: Bool = SpeechModel.deviceRunsGiga
    ) -> SpeechModel {
        let needsBig = languages.contains(.kazakh) || languages.contains(.russian)
        guard needsBig else { return .baseEnglish }
        if runsGiga {
            return .giga
        }
        if supported.contains(SpeechModel.large.rawValue) {
            return .large
        }
        if supported.contains(SpeechModel.small.rawValue) {
            return .small
        }
        return .base
    }
}
