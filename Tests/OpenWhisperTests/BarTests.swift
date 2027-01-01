import AppKit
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

    /// Only on GitHub's machine, because it shows the real bar. `CI` alone is not enough: somebody may set that on their own Mac.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil)) func onlyTheBarItselfTakesClicks() async throws {
        _ = NSApplication.shared
        let bar = Bar(meter: VoiceMeter())
        func window(at x: CGFloat) -> Int { NSWindow.windowNumber(at: NSPoint(x: x, y: bar.picture.frame.midY), belowWindowWithWindowNumber: 0) }
        for state in [BarModel.State.listening(isScribe: false, since: .now), .notice("Click here", sign: "xmark", isButton: true), .answer("Twice is like once")] {
            bar.show(state)
            for _ in 0..<100 where window(at: bar.picture.frame.midX) != bar.touch.windowNumber { try await Task.sleep(for: .milliseconds(20)) }
            #expect(window(at: bar.picture.frame.midX) == bar.touch.windowNumber, "\(state)")
            #expect(bar.touch.frame.width < bar.picture.frame.width && window(at: bar.touch.frame.minX - 5) != bar.picture.windowNumber, "\(state)")
        }
        bar.show(.working(isScribe: false))
        #expect(!bar.touch.isVisible && bar.picture.isVisible)
        bar.show(.answer(String(repeating: "one two three four five ", count: 12)))
        #expect(bar.picture.frame.height > 120)
        bar.show(.hidden)
        #expect(!bar.picture.isVisible)
    }
}
