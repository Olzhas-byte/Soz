import Foundation

/// Languages the user can pick. The raw value is the Whisper language code.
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

/// Whisper models the app can install. The raw value is the folder name in the
/// `argmaxinc/whisperkit-coreml` repository, which is also the download variant.
enum SpeechModel: String {
    case baseEnglish = "openai_whisper-base.en"
    case base = "openai_whisper-base"
    case small = "openai_whisper-small"
    case large = "openai_whisper-large-v3-v20240930_626MB"

    /// Download size, measured from the repository file list.
    var megabytes: Int {
        switch self {
        case .baseEnglish, .base: return 147
        case .small: return 487
        case .large: return 627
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
        }
    }

    /// The model that fits the hardest of the chosen languages.
    /// `supported` is the list of model names this device can run.
    static func best(for languages: Set<SpeechLanguage>, supported: Set<String>) -> SpeechModel {
        let wanted: SpeechModel
        // The small model garbles real Russian speech, so Russian gets the large one too.
        if languages.contains(.kazakh) || languages.contains(.russian) {
            wanted = .large
        } else {
            wanted = .baseEnglish
        }
        if supported.contains(wanted.rawValue) {
            return wanted
        }
        if wanted == .large, supported.contains(SpeechModel.small.rawValue) {
            return .small
        }
        return languages == [.english] ? .baseEnglish : .base
    }
}
