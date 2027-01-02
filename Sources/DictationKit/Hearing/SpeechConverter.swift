import AVFoundation

/// Changes sound from any sample rate to the 16 kHz the recognizer needs.
/// It keeps its converter between calls, so there is no click where two pieces meet.
/// Only the thread that delivers the audio calls `convert`.
public final class SpeechConverter: @unchecked Sendable {
    private static let format = AVAudioFormat(standardFormatWithSampleRate: Double(VoiceMeter.sampleRate), channels: 1)!
    private var converter: AVAudioConverter?

    public init() {}

    public func convert(_ samples: [Float], from rate: Double) -> [Float] {
        guard let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return [] }
        if converter?.inputFormat != from { converter = AVAudioConverter(from: from, to: Self.format) }
        let capacity = AVAudioFrameCount(Double(samples.count) * Self.format.sampleRate / rate) + 256
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return [] }
        var used = 0
        // It loses a part of what it gets beyond what it asks for.
        converter.convert(to: output, error: nil) { wanted, status in
            let next = Array(samples.dropFirst(used).prefix(Int(wanted)))
            used += next.count
            status.pointee = next.isEmpty ? .noDataNow : .haveData
            return next.isEmpty ? nil : Self.buffer(of: next, in: from)
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    static func buffer(of samples: [Float], in format: AVAudioFormat = format) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }
}
