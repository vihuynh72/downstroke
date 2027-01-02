import DictationKit
import SwiftUI

/// The voice of the person as a row of strokes. The newest sound is in the middle and runs out to both sides, so it moves with every
/// word and always takes the same room. In silence only dots are left.
struct Wave: View {
    let meter: VoiceMeter
    /// While the words are written down, a light runs over the dots instead.
    var isWorking = false
    @Environment(\.accessibilityReduceMotion) private var isCalm

    static let count = 19, stroke = 3.0, pitch = 6.0, tall = 20.0
    static let width = Double(count - 1) * pitch + stroke

    var body: some View {
        TimelineView(.animation(minimumInterval: isCalm ? 0.25 : 1 / 60)) { time in
            let now = time.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let heights = Self.heights { meter.level(at: now - $0) }
                for (i, height) in heights.enumerated() {
                    let stroke = CGRect(x: Double(i) * Self.pitch, y: (size.height - height) / 2, width: Self.stroke, height: height)
                    canvas.fill(Path(roundedRect: stroke, cornerRadius: Self.stroke / 2), with: .color(Ink.ink.opacity(isWorking ? Self.light(on: i, at: now, isCalm: isCalm) : 1)))
                }
            }
        }
        .frame(width: Self.width, height: Self.tall)
    }

    /// `level` is how loud it was so many seconds ago.
    static func heights(level: (Double) -> Double) -> [Double] {
        (0..<count).map { i in
            let way = Double(abs(i - count / 2)) / Double(count / 2)
            // Neighbours are not equally high, as in a real voice, and the row ends softly.
            let share = (1 - 0.6 * way * way) * ((i - count / 2).isMultiple(of: 2) ? 1 : 0.72)
            return stroke + (tall - stroke) * min(1, 1.25 * level(0.03 + 0.38 * way)) * share
        }
    }

    private static func light(on i: Int, at now: Double, isCalm: Bool) -> Double {
        guard !isCalm else { return 0.6 }
        let place = (now / 1.1).truncatingRemainder(dividingBy: 1) * Double(count + 8) - 4, distance = Double(i) - place
        return 0.28 + 0.72 * exp(-distance * distance / 6)
    }
}
