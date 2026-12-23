import AVFoundation

/// Reads an audio file piece by piece as mono 16 kHz float samples in [-1, 1].
/// A meeting of several hours would not fit in memory at once.
final class AudioPieces {
    enum Failure: Error {
        case unreadable
    }

    private static let rate = 16_000
    private static let pieceLength = 5 * 60 * rate

    private let file: AVAudioFile
    private let converter: AVAudioConverter?
    private let target: AVAudioFormat
    /// Read from the file but not handed out yet.
    private var rest: [Float] = []

    /// Samples handed out so far, counted from the beginning of the recording.
    private(set) var position: Int

    /// Samples in the whole file, at 16 kHz.
    let total: Int

    init(url: URL, from position: Int = 0) throws {
        file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard file.length > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Self.rate), channels: 1, interleaved: false) else {
            throw Failure.unreadable
        }
        self.target = target
        self.position = position
        total = Int(Double(file.length) * Double(Self.rate) / source.sampleRate)
        if source.sampleRate == target.sampleRate, source.channelCount == 1, source.commonFormat == .pcmFormatFloat32 {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: source, to: target) else { throw Failure.unreadable }
            self.converter = converter
        }
        if position > 0 {
            file.framePosition = min(file.length, AVAudioFramePosition(Double(position) * source.sampleRate / Double(Self.rate)))
        }
    }

    /// About five minutes of sound, cut at a quiet moment so that no word is torn. Nil at the end.
    func next() throws -> [Float]? {
        while rest.count < Self.pieceLength, let more = try read() {
            rest += more
        }
        guard !rest.isEmpty else { return nil }
        let cut = rest.count < Self.pieceLength ? rest.count : Self.quietPlace(in: rest)
        let piece = Array(rest[..<cut])
        rest.removeFirst(cut)
        position += cut
        return piece
    }

    /// The middle of the quietest fifth of a second in the last fifteen seconds.
    private static func quietPlace(in samples: [Float]) -> Int {
        let window = rate / 5
        var best = samples.count
        var lowest = Float.greatestFiniteMagnitude
        var start = samples.count - 15 * rate
        while start + window <= samples.count {
            var energy: Float = 0
            for sample in samples[start..<(start + window)] { energy += sample * sample }
            if energy < lowest {
                lowest = energy
                best = start + window / 2
            }
            start += window / 2
        }
        return best
    }

    private func read() throws -> [Float]? {
        guard file.framePosition < file.length else { return nil }
        let source = file.processingFormat
        guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(source.sampleRate * 10)) else {
            throw Failure.unreadable
        }
        do {
            try file.read(into: input)
        } catch {
            // A recording that was cut short may end in the middle of a frame: what came before is good.
            if position > 0 || !rest.isEmpty { return nil }
            throw error
        }
        guard input.frameLength > 0 else { return nil }
        guard let converter else { return Self.copy(input) }

        let capacity = AVAudioFrameCount(Double(input.frameLength) * target.sampleRate / source.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw Failure.unreadable
        }
        var consumed = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            if consumed {
                // More comes with the next call.
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        if let conversionError {
            throw conversionError
        }
        return Self.copy(output)
    }

    private static func copy(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channel = buffer.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
    }
}
