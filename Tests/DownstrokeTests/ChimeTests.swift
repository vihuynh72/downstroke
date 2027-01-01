import AVFoundation
import Testing
@testable import Downstroke

@Suite struct ChimeTests {
    /// It begins and ends in silence, or it would click, and it stays far below what is possible.
    @Test func isSoftAndShort() throws {
        let data = Chime.wave([880, 1174.7])
        #expect(try abs(AVAudioPlayer(data: data).duration - 0.35) < 0.001)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }.map { abs(Int($0)) }
        #expect(samples.first == 0 && samples.suffix(400).max()! < 120)
        #expect((2_000...6_000).contains(samples.max()!))
    }
}
