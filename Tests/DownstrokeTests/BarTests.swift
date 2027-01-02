import AppKit
import DictationKit
import Foundation
import Testing
@testable import Downstroke

@MainActor @Suite struct BarTests {
    @Test func inSilenceOnlyDotsAreLeft() { #expect(Wave.heights { _ in 0 } == [Double](repeating: Wave.stroke, count: Wave.count)) }

    /// What was said last stands in the middle, and runs out to both sides.
    @Test func aWordRunsFromTheMiddleToBothSides() {
        let first = Wave.heights { $0 < 0.1 ? 1 : 0 }, later = Wave.heights { $0 > 0.3 ? 1 : 0 }
        #expect(first == first.reversed() && later == later.reversed())
        #expect(first.max() == first[Wave.count / 2] && first[0] == Wave.stroke && later[0] > Wave.stroke && later[Wave.count / 2] == Wave.stroke)
        #expect(Wave.heights { _ in 1 }.allSatisfy { $0 > Wave.stroke && $0 <= Wave.tall })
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
