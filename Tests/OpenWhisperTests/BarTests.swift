import DictationKit
import Foundation
import Testing
@testable import OpenWhisper

@MainActor @Suite struct BarTests {
    private func line(_ levels: [Double]) -> VoiceLine {
        var line = VoiceLine()
        for level in levels { line.add(level) }
        return line
    }

    @Test func aPauseIsOneGapHoweverLongItLasts() {
        let short = line([0.5, 0, 0, 0.7]), long = line([0.5] + [Double](repeating: 0, count: 60) + [0.7])
        #expect(short.strokes == [0.5, nil, 0.7] && long == short)
    }

    @Test func oneQuietMomentBelongsToTheWord() {
        #expect(line([0.5, 0.02, 0.7]).strokes == [0.5, 0.7])
    }

    @Test func nothingStandsThereBeforeTheFirstWord() {
        #expect(line([0, 0, 0, 0]).strokes.isEmpty)
    }

    @Test func itKnowsWhetherSomebodySpeaks() {
        #expect(line([0, 0]).isWaiting && !line([0.5, 0]).isWaiting && !line([0, 0, 0.5]).isWaiting)
    }

    @Test func itKeepsWhatFits() {
        #expect(line([Double](repeating: 1, count: 500)).strokes.count == VoiceLine.longest)
    }

    @Test func theBarIsAsLongAsWhatItHasHeard() {
        let lengths = [[], [0.5], [0.5, 0.5], [0.5, 0.5, 0, 0], [0.5, 0.5, 0, 0, 0.5]].map { BarView.width(of: line($0)) }
        #expect(lengths == [2, 7, 12, 16, 21])
        // The newest stroke makes room little by little.
        #expect(BarView.width(of: line([0.5, 0.5]), newest: 0) == 7)
    }

    @Test func everyDictationBeginsWithAnEmptyLine() {
        let bar = BarModel(meter: VoiceMeter())
        bar.state = .listening(isScribe: false)
        bar.write(0.5, at: .now)
        // Letting go of the key does not begin again.
        bar.state = .listening(isScribe: false, since: .now)
        #expect(bar.line.strokes == [0.5])
        bar.state = .working(isScribe: false)
        #expect(bar.line.strokes == [0.5])
        bar.state = .listening(isScribe: true)
        #expect(bar.line.strokes.isEmpty)
        bar.state = .hidden
    }
}
