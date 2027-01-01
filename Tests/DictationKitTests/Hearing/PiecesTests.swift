import Foundation
import Testing
@testable import DictationKit

@Suite struct PiecesTests {
    /// The cuts in seconds of a voice and of silence in turns, beginning with the voice.
    private func cuts(_ seconds: Double...) -> [Double] {
        var cutter = Cutter(), cuts: [Int] = []
        for (i, part) in seconds.enumerated() {
            for piece in 0..<Int((part * 100).rounded()) {
                // Ten syllables a second, because a sound that never changes is a fan.
                let volume: Float = i % 2 == 0 && piece % 10 < 8 ? 0.1 : 0.0005
                if let cut = cutter.hear((0..<160).map { $0 % 2 == 0 ? volume : -volume }) { cuts.append(cut) }
            }
        }
        return cuts.map { Double($0) / 16_000 }
    }

    private func expect(_ cuts: [Double], at places: [Double]) {
        #expect(cuts.count == places.count && zip(cuts, places).allSatisfy { abs($0 - $1) < 0.05 }, "\(cuts)")
    }

    @Test func aDictationUpToTwentySecondsStaysWhole() { expect(cuts(9, 1, 9, 0.9), at: []) }

    @Test func thenTheNextPauseCutsIt() {
        expect(cuts(15, 1, 8, 0.3, 2, 1, 10), at: [26.55])
        // In the middle of the pause, also when that began long before.
        expect(cuts(17, 4), at: [18.5])
    }

    @Test func withoutAPauseItIsCutWhereItIsQuietest() {
        expect(cuts(28, 0.15, 10), at: [28.08])
        // A short pause at the last moment is better than a place before it.
        expect(cuts(26, 0.1, 3.7, 0.4, 10), at: [29.9])
    }

    /// Nothing new has been said, so there is nothing to read.
    @Test func aLongSilenceIsNotCutAgain() { expect(cuts(21, 25), at: [21.25]) }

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
