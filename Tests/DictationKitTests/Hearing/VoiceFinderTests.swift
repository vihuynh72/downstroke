import Testing
@testable import DictationKit

@Suite struct VoiceFinderTests {
    private func noise(_ seconds: Double, volume: Float) -> [Float] {
        var random = SystemRandomNumberGenerator()
        return (0..<Int(seconds * 16_000)).map { _ in Float.random(in: -volume...volume, using: &random) }
    }

    @Test(arguments: [0, 0.3, 1, 4]) func aQuietRoomIsNoVoice(seconds: Double) {
        #expect(VoiceFinder.voice(in: noise(seconds, volume: 0.001)) == nil)
    }

    @Test func aKeyboardIsNoVoice() {
        let key = noise(0.01, volume: 0.3) + noise(0.14, volume: 0.001)
        #expect(VoiceFinder.voice(in: (0..<10).flatMap { _ in key }) == nil)
    }
}
