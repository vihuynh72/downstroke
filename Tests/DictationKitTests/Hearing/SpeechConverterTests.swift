import Foundation
import Testing
@testable import DictationKit

@Suite struct SpeechConverterTests {
    /// The tone comes in pieces as small as the microphone's, and no click may show where two of them meet.
    @Test(arguments: [16_000.0, 24_000, 44_100, 48_000, 96_000]) func keepsAToneWholeFromAnyRate(rate: Double) {
        let converter = SpeechConverter()
        let tone = (0..<Int(rate)).map { 0.2 * Float(sin(2 * .pi * 440 * Double($0) / rate)) }
        let out = stride(from: 0, to: tone.count, by: 480).flatMap {
            converter.convert(Array(tone[$0..<min($0 + 480, tone.count)]), from: rate)
        }
        #expect(abs(out.count - 16_000) < 200)
        #expect(abs((out.max() ?? 0) - 0.2) < 0.02)
        #expect(zip(out, out.dropFirst()).allSatisfy { abs($0 - $1) < 0.04 })
    }

    /// Sound that had to wait comes in large pieces, and the converter takes only a few thousand samples at a time.
    @Test(arguments: [[4257], [700, 9000, 1, 5000, 0, 4100], [32_768, 3200]]) func losesNothingOfALargePiece(sizes: [Int]) {
        let converter = SpeechConverter(), sound = (0..<sizes.reduce(0, +)).map { Float($0 % 977) / 1_000 }
        var out: [Float] = [], given = 0
        for size in sizes {
            out += converter.convert(Array(sound[given..<given + size]), from: 16_000)
            given += size
        }
        #expect(out.count == sound.count)
        #expect(out == sound)
    }

    @Test func followsADeviceWithAnotherRate() {
        let converter = SpeechConverter()
        _ = converter.convert([Float](repeating: 0, count: 4800), from: 48_000)
        #expect(abs(converter.convert([Float](repeating: 0, count: 2400), from: 24_000).count - 1600) < 200)
    }
}
