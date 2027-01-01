import Foundation
import Testing
@testable import DictationKit

@Suite struct LoudnessTests {
    /// The silence after noise that is as loud as `decibels`, a tenth of a second for each.
    private func silence(after decibels: [Float]) -> Double {
        var random = SystemRandomNumberGenerator(), loudness = Loudness()
        for level in decibels {
            let volume = pow(10, level / 20) * Float(3).squareRoot()
            // As many samples at a time as a microphone sends.
            for _ in 0..<10 { loudness.hear((0..<160).map { _ in Float.random(in: -volume...volume, using: &random) }) }
        }
        return loudness.silence
    }

    private let voice: [Float] = [-65, -65, -20, -25, -20, -22, -20]

    @Test func countsFromTheLastMomentOfAVoice() {
        #expect(silence(after: []) == 0 && silence(after: voice) == 0)
        #expect(silence(after: voice + [-65]) == 0.1)
        #expect(silence(after: voice + [Float](repeating: -65, count: 30)) == 3)
        // The quiet end of a word belongs to it.
        #expect(silence(after: voice + [-45]) == 0)
    }

    /// The voice goes on sounding in an empty room, and a fan never stops.
    @Test func anEchoAndAFanAreNoVoice() {
        #expect(silence(after: [-75, -75, -20, -25, -20, -22, -20, -40, -52]) == 0.1)
        #expect(silence(after: [-40, -41, -20, -25, -20, -22, -20, -40]) == 0.1)
        #expect(silence(after: [-40, -41, -20, -25, -20, -22, -20, -30]) == 0)
    }

    @Test func aRoomWithoutAVoiceIsSilent() {
        #expect(silence(after: [-60, -61, -60]) == 0.3)
        // It remembers five seconds.
        #expect(silence(after: voice + [Float](repeating: -60, count: 90)) == 5)
    }

    /// Some microphones send so much at a time that a short word begins and ends in it.
    @Test func noticesAVoiceInTheMiddleOfWhatComes() {
        var loudness = Loudness()
        func hear(_ volumes: [Float]) { loudness.hear(volumes.flatMap { [Float](repeating: $0, count: 320) }) }
        hear([Float](repeating: 0.001, count: 20))
        #expect(!loudness.isVoice)
        hear([0.001, 0.1, 0.1, 0.001, 0.001])
        #expect(loudness.isVoice && loudness.silence == 0.04)
        hear([0.001, 0.001])
        #expect(!loudness.isVoice && loudness.silence == 0.08)
    }
}
