// Does a recording survive when the app is killed? Compares .m4a and .aac (ADTS), then checks the lossless move to .m4a.
import AVFoundation
import Foundation

let settings: [String: Any] = [
    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
    AVSampleRateKey: 16_000,
    AVNumberOfChannelsKey: 1,
    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
]

func describe(_ url: URL) -> String {
    let bytes = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? -1
    var parts = ["\(url.lastPathComponent) bytes=\(bytes)"]
    do {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 160_000)!
        var frames = 0
        while true {
            do { try file.read(into: buffer, frameCount: 160_000) } catch { parts.append("read stopped: \(error)"); break }
            if buffer.frameLength == 0 { break }
            frames += Int(buffer.frameLength)
        }
        parts.append(String(format: "length=%.2fs read=%.2fs rate=%.0f", Double(file.length) / file.processingFormat.sampleRate, Double(frames) / file.processingFormat.sampleRate, file.processingFormat.sampleRate))
    } catch {
        parts.append("cannot open: \(error)")
    }
    do { parts.append(String(format: "player=%.2fs", try AVAudioPlayer(contentsOf: url).duration)) } catch { parts.append("player: \(error)") }
    return parts.joined(separator: " | ")
}

let arguments = CommandLine.arguments
let mode = arguments[1]
let url = URL(fileURLWithPath: arguments[2])

switch mode {
case "write":
    // Writes like the recorder does and never closes the file.
    let source = try AVAudioFile(forReading: URL(fileURLWithPath: arguments[3]))
    let target = try AVAudioFile(forWriting: url, settings: settings)
    let input = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: AVAudioFrameCount(source.length))!
    try source.read(into: input)
    let converter = AVAudioConverter(from: source.processingFormat, to: target.processingFormat)!
    let output = AVAudioPCMBuffer(pcmFormat: target.processingFormat, frameCapacity: AVAudioFrameCount(Double(input.frameLength) * 16_000 / source.processingFormat.sampleRate) + 1024)!
    var given = false
    converter.convert(to: output, error: nil) { _, status in
        if given { status.pointee = .endOfStream; return nil }
        given = true
        status.pointee = .haveData
        return input
    }
    try target.write(from: output)
    print("written \(output.frameLength) frames")
    fflush(stdout)
    kill(getpid(), SIGKILL)
case "record":
    let recorder = try AVAudioRecorder(url: url, settings: settings)
    print("record() = \(recorder.record())")
    fflush(stdout)
    Thread.sleep(forTimeInterval: 6)
    print(String(format: "time %.2f", recorder.currentTime))
    fflush(stdout)
    if arguments.count > 3 { recorder.stop() } else { kill(getpid(), SIGKILL) }
case "read":
    print(describe(url))
case "move":
    let target = URL(fileURLWithPath: arguments[3])
    let export = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetPassthrough)!
    export.outputURL = target
    export.outputFileType = .m4a
    let done = DispatchSemaphore(value: 0)
    let start = Date()
    export.exportAsynchronously { done.signal() }
    done.wait()
    print(String(format: "status %d in %.2fs %@", export.status.rawValue, Date().timeIntervalSince(start), String(describing: export.error)))
    print(describe(target))
default:
    break
}
