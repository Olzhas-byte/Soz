import Foundation

/// One file of a model: where it comes from, where it goes and what it must be.
struct ModelFile: Sendable {
    let url: URL
    let destination: URL
    let bytes: Int64
    let sha256: String?

    /// The last parts of the address: enough to tell the files of all models apart.
    var key: String {
        url.pathComponents.suffix(4).joined(separator: "_")
    }
}

/// Which files make up each Whisper model. The list is pinned to one revision of `argmaxinc/whisperkit-coreml`,
/// so that they can be downloaded by iOS itself: WhisperKit downloads only while the app is open.
enum WhisperFiles {
    private struct List: Decodable {
        struct File: Decodable {
            let path: String
            let bytes: Int64
            let sha256: String?
        }

        struct Tokenizer: Decodable {
            let repository: String
            let revision: String
            let files: [File]
        }

        let revision: String
        let models: [String: [File]]
        /// The dictionaries lie apart from the models.
        let tokenizers: [String: Tokenizer]
    }

    private static let list: List = {
        let url = Bundle.main.url(forResource: "WhisperFiles", withExtension: "json")!
        return try! JSONDecoder().decode(List.self, from: Data(contentsOf: url))
    }()

    /// The biggest file first. `repositories` is where WhisperKit looks for what it has downloaded.
    static func files(of model: SpeechModel, in repositories: URL) -> [ModelFile] {
        var files = make(list.models[model.rawValue] ?? [], "argmaxinc/whisperkit-coreml", list.revision, model.rawValue + "/", repositories)
        if let tokenizer = list.tokenizers[model.rawValue] {
            files += make(tokenizer.files, tokenizer.repository, tokenizer.revision, "", repositories)
        }
        return files.sorted { $0.bytes > $1.bytes }
    }

    private static func make(_ files: [List.File], _ repository: String, _ revision: String, _ folder: String, _ repositories: URL) -> [ModelFile] {
        files.map { file in
            ModelFile(
                url: URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(folder)\(file.path)")!,
                destination: repositories.appendingPathComponent(repository + "/" + folder + file.path),
                bytes: file.bytes,
                sha256: file.sha256
            )
        }
    }
}
