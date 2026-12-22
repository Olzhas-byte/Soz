import Foundation
import llama

/// A loaded language model. Not thread-safe: used by one extraction at a time.
final class LlamaRunner: @unchecked Sendable {
    enum Failure: Error {
        case cannotLoad
        case badGrammar
        case tooLong
        case decode(Int32)
    }

    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocab: OpaquePointer
    private static let contextSize = 2048
    private static let batchSize = 512

    private static let startBackend: Void = {
        llama_backend_init()
        #if !DEBUG
        llama_log_set({ _, _, _ in }, nil)
        #endif
    }()

    init(path: String) throws {
        _ = Self.startBackend

        var modelOptions = llama_model_default_params()
        var contextOptions = llama_context_default_params()
        #if targetEnvironment(simulator)
        // The simulator's graphics are not a real Metal device.
        modelOptions.n_gpu_layers = 0
        contextOptions.offload_kqv = false
        contextOptions.op_offload = false
        #endif
        guard let model = llama_model_load_from_file(path, modelOptions) else { throw Failure.cannotLoad }

        contextOptions.n_ctx = UInt32(Self.contextSize)
        contextOptions.n_batch = UInt32(Self.batchSize)
        contextOptions.n_ubatch = UInt32(Self.batchSize)
        let threads = Int32(max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2)))
        contextOptions.n_threads = threads
        contextOptions.n_threads_batch = threads
        guard let context = llama_init_from_model(model, contextOptions), let vocab = llama_model_get_vocab(model) else {
            llama_model_free(model)
            throw Failure.cannotLoad
        }
        self.model = model
        self.context = context
        self.vocab = vocab
    }

    deinit {
        llama_free(context)
        llama_model_free(model)
    }

    /// Continues the prompt with the likeliest text the grammar allows.
    func complete(_ prompt: String, grammar: String, maxTokens: Int = 700) throws -> String {
        guard let rules = llama_sampler_init_grammar(vocab, grammar, "root") else { throw Failure.badGrammar }
        defer { llama_sampler_free(rules) }

        llama_memory_clear(llama_get_memory(context), true)
        let tokens = try tokenize(prompt)
        guard tokens.count + maxTokens <= Self.contextSize else { throw Failure.tooLong }
        for start in stride(from: 0, to: tokens.count, by: Self.batchSize) {
            try decode(Array(tokens[start..<min(start + Self.batchSize, tokens.count)]))
        }

        var bytes: [UInt8] = []
        for _ in 0..<maxTokens {
            try Task.checkCancellation()
            guard let token = nextToken(allowedBy: rules), !llama_vocab_is_eog(vocab, token) else { break }
            llama_sampler_accept(rules, token)
            bytes += piece(of: token)
            try decode([token])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func nextToken(allowedBy rules: UnsafeMutablePointer<llama_sampler>) -> llama_token? {
        guard let logits = llama_get_logits_ith(context, -1) else { return nil }
        let count = Int(llama_vocab_n_tokens(vocab))

        // Checking one token against the grammar is far cheaper than checking all of them,
        // and the model's first choice is nearly always allowed.
        var best = 0
        for index in 1..<count where logits[index] > logits[best] {
            best = index
        }
        var first = [llama_token_data(id: llama_token(best), logit: logits[best], p: 0)]
        apply(rules, to: &first)
        if first[0].logit > -.infinity { return first[0].id }

        var all = (0..<count).map { llama_token_data(id: llama_token($0), logit: logits[$0], p: 0) }
        apply(rules, to: &all)
        guard let allowed = all.max(by: { $0.logit < $1.logit }), allowed.logit > -.infinity else { return nil }
        return allowed.id
    }

    private func apply(_ rules: UnsafeMutablePointer<llama_sampler>, to candidates: inout [llama_token_data]) {
        candidates.withUnsafeMutableBufferPointer { buffer in
            var array = llama_token_data_array(data: buffer.baseAddress, size: buffer.count, selected: -1, sorted: false)
            llama_sampler_apply(rules, &array)
        }
    }

    private func decode(_ tokens: [llama_token]) throws {
        var tokens = tokens
        let status = tokens.withUnsafeMutableBufferPointer { buffer in
            llama_decode(context, llama_batch_get_one(buffer.baseAddress, Int32(buffer.count)))
        }
        guard status == 0 else { throw Failure.decode(status) }
    }

    private func tokenize(_ text: String) throws -> [llama_token] {
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 8)
        let count = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), false, true)
        guard count > 0 else { throw Failure.tooLong }
        return Array(tokens.prefix(Int(count)))
    }

    private func piece(of token: llama_token) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        return count > 0 ? buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) } : []
    }
}
