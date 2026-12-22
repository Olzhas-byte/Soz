import Foundation

/// The language model that turns text into tasks: Qwen 3.5 0.8B (Apache 2.0), run by llama.cpp.
enum TaskModel {
    static let name = "Qwen3.5-0.8B-Q4_K_M"
    /// Pinned to one revision, so the file cannot change under the checksum.
    static let url = URL(string: "https://huggingface.co/unsloth/Qwen3.5-0.8B-GGUF/resolve/6ab461498e2023f6e3c1baea90a8f0fe38ab64d0/Qwen3.5-0.8B-Q4_K_M.gguf")!
    static let bytes: Int64 = 532_517_120
    static let sha256 = "bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517"

    static var sizeText: String {
        "533 " + String(localized: "MB")
    }

    /// Kept next to the speech models but outside their folder, which is cleaned when languages change.
    static var location: URL {
        var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TaskModel", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
        }
        return folder.appendingPathComponent(name + ".gguf")
    }

    static func download(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try await ModelDownloader(destination: location, expectedBytes: bytes, onProgress: onProgress).download(from: url)
        guard try ModelDownloader.sha256(of: location) == sha256 else {
            try? FileManager.default.removeItem(at: location)
            throw ModelDownloader.Failure.corrupted
        }
    }
}

/// Instructions and examples for the model. The same file is used by `experiments/tasks`.
struct TaskPrompt: Decodable {
    struct Example: Decodable {
        var note: String
        var answer: String
    }

    var system: String
    var examples: [Example]

    private static let all: [String: TaskPrompt] = {
        let url = Bundle.main.url(forResource: "TaskPrompt", withExtension: "json")!
        return try! JSONDecoder().decode([String: TaskPrompt].self, from: Data(contentsOf: url))
    }()

    /// Examples in the language of the note: with foreign ones the small model translates the note.
    static func text(for note: String) -> String {
        all[TaskRules.language(of: note)]!.text(for: note)
    }

    /// The Qwen chat format with thinking switched off.
    private func text(for note: String) -> String {
        var text = "<|im_start|>system\n\(system)<|im_end|>\n"
        for example in examples {
            text += "<|im_start|>user\n\(example.note)<|im_end|>\n<|im_start|>assistant\n\(example.answer)<|im_end|>\n"
        }
        return text + "<|im_start|>user\n\(note)<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
    }

    /// Only this JSON can come out of the model.
    static let grammar = #"""
    root ::= "{\"tasks\":[" ( task ( "," task )* )? "]}"
    task ::= "{\"source\":" string ",\"title\":" string ",\"list\":" list "}"
    list ::= "\"work\"" | "\"personal\"" | "\"home\"" | "\"shopping\"" | "\"health\"" | "\"finance\"" | "\"study\"" | "\"other\""
    string ::= "\"" char* "\""
    char ::= [^"\\\x7F\x00-\x1F] | "\\" ( ["\\/bfnrt] | "u" [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] )
    """#
}
