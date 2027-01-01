import Foundation
import Testing
@testable import DictationKit

@Suite struct PiecesTests {
    private var cutter = Cutter()

    /// Hears a voice and silence in turns, in seconds and beginning with the voice, and returns where it cuts.
    private mutating func cuts(_ seconds: Double...) -> [Double] {
        var cuts: [Int] = []
        for (i, part) in seconds.enumerated() {
            for piece in 0..<Int((part * 100).rounded()) {
                // Ten syllables a second, because a sound that never changes is a fan.
                let volume: Float = i % 2 == 0 && piece % 10 < 7 ? 0.1 : 0.0005
                if let cut = cutter.hear((0..<160).map { $0 % 2 == 0 ? volume : -volume }) { cuts.append(cut) }
            }
        }
        return cuts.map { Double($0) / 16_000 }
    }

    @Test mutating func aDictationUpToThirtyFiveSecondsStaysWhole() { #expect(cuts(9, 1, 20, 2, 2.9) == []) }

    /// Only the last five seconds count, because a short piece is read badly.
    @Test mutating func aLongerOneIsCutWhereItWasQuietest() {
        let cuts = cuts(28, 1, 3, 0.15, 5)
        #expect(cuts.count == 1 && abs(cuts[0] - 32.05) < 0.05, "\(cuts)")
        #expect(cutter.hasVoice)
    }

    @Test mutating func afterACutInALongSilenceNobodyHasSpokenYet() {
        #expect(cuts(20, 16).count == 1 && !cutter.hasVoice)
        #expect(cuts(0.1).isEmpty && cutter.hasVoice)
    }

    @Test(arguments: [
        // A pause in the middle of a sentence, and one at its end.
        ("And the date will be.", "The sixth, and then I am leaving.", "the date will be the sixth, and then", "And the date will be the sixth, and then I am leaving."),
        ("It still does not work.", "Can you look at it?", "does not work. Can you look at", "It still does not work. Can you look at it?"),
        ("My number is six one five.", "Five zero six.", "is six one five, five zero", "My number is six one five, five zero six."),
        // It can hear a word in another way, and names and "I" stay as they are.
        ("I want to.", "Know if there is more.", "but I want to now if there is", "I want to know if there is more."),
        ("We should ask.", "Julia about it.", "We should ask Julia about", "We should ask Julia about it."),
        ("That is what.", "I'm looking for.", "is what I'm looking for", "That is what I'm looking for."),
        // Nothing fits: it was noise, or one of the two is only silence.
        ("One two three.", "Four five six.", "Something else here", "One two three. Four five six."),
        ("One two three.", "Four five six.", "Four five six.", "One two three. Four five six."),
        ("One two three.", "", "One two three.", "One two three."), ("", "Four five six.", "Four five", "Four five six."),
    ]) func aSentenceGoesOnAfterAPause(first: String, second: String, across: String, whole: String) {
        #expect(joined(first, second, across: across) == whole)
    }
}
