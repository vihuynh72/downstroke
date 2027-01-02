import AVFoundation
import Testing
@testable import Downstroke

@Suite struct ChimeTests {
    /// The loudspeakers are muted soon after the first one, and nobody wants to wait for the second.
    @Test func bothAreThereAndShort() throws {
        #expect(Chime.begin != Chime.end)
        for file in [Chime.begin, Chime.end] { #expect(try AVAudioPlayer(contentsOf: file).duration < 0.5) }
    }
}
