import SwiftUI

/// A strip that is as long as what it has heard. It begins as a cursor that blinks, and the strokes of the voice run out behind it.
struct BarView: View {
    let bar: BarModel
    @Environment(\.accessibilityReduceMotion) private var isCalm

    static let height = 36.0
    private static let stroke = 2.5, pitch = 5.0, gap = 9.0, tall = 16.0

    var body: some View {
        HStack(alignment: isAnswer ? .top : .center, spacing: 10) {
            switch bar.state {
            case .hidden: EmptyView()
            case .listening(let isScribe, let since):
                if isScribe { sign("pencil") }
                writing
                if let since {
                    TimelineView(.periodic(from: since, by: 1)) { time in
                        Text(Duration.seconds(max(0, time.date.timeIntervalSince(since))), format: .time(pattern: .minuteSecond)).font(Ink.number)
                    }
                    .foregroundStyle(Ink.muted)
                    sign("stop.fill")
                }
            case .working(let isScribe):
                if isScribe { sign("pencil") }
                waiting
            case .notice(let words, let sign, let isButton):
                self.sign(sign)
                Text(words).font(Ink.words).foregroundStyle(Ink.ink).lineLimit(1)
                if isButton { self.sign("chevron.right") }
            case .answer(let words):
                sign("pencil").padding(.top, 2)
                Text(words).font(Ink.answer).foregroundStyle(Ink.ink).lineSpacing(4)
                    .frame(maxWidth: 380, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                sign("xmark", Ink.muted).padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isAnswer ? 12 : 0)
        .frame(minHeight: Self.height)
        .background(Ink.ground, in: shape)
        .overlay(shape.strokeBorder(Ink.hairline))
        .opacity(bar.state == .hidden ? 0 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    private var isAnswer: Bool { if case .answer = bar.state { true } else { false } }

    private var shape: some InsettableShape { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    private func sign(_ name: String, _ color: Color = Ink.ink) -> some View {
        Image(systemName: name).font(.system(size: 12, weight: .medium)).foregroundStyle(color).frame(width: 16)
    }

    private var label: String {
        switch bar.state {
        case .hidden: ""
        case .listening(let isScribe, _): isScribe ? "Scribe is listening" : "Listening"
        case .working: "Writing"
        case .notice(let words, _, _), .answer(let words): words
        }
    }

    /// The strokes and the cursor, which blinks while nobody speaks.
    private var writing: some View {
        TimelineView(.animation) { time in
            let line = bar.line, age = time.date.timeIntervalSince(bar.time)
            // The newest stroke takes the time until the next one could come, so that the line runs instead of jumping.
            let newest = isCalm ? 1 : min(1, age * VoiceLine.rate)
            Canvas { canvas, size in
                var x = size.width - 2 - Self.pitch * newest
                for (i, stroke) in line.strokes.enumerated().reversed() {
                    guard let stroke else { x -= Self.gap - Self.pitch; continue }
                    let tall = (4 + (Self.tall - 4) * stroke) * (i == line.strokes.count - 1 ? newest : 1)
                    draw(CGRect(x: x, y: size.height / 2 + Self.tall / 2 - tall, width: Self.stroke, height: tall), on: canvas)
                    x -= Self.pitch
                }
                let isOn = !line.isWaiting || age.truncatingRemainder(dividingBy: 1.06) < 0.53
                if isOn { draw(CGRect(x: size.width - 2, y: size.height / 2 - 9, width: 2, height: 18), on: canvas) }
            }
            .frame(width: Self.width(of: line, newest: newest), height: Self.height)
        }
    }

    static func width(of line: VoiceLine, newest: Double = 1) -> Double {
        let gaps = line.strokes.count { $0 == nil }, strokes = Double(line.strokes.count - gaps)
        return 2 + max(0, strokes - (line.strokes.last == .some(nil) ? 0 : 1 - newest)) * pitch + Double(gaps) * (gap - pitch)
    }

    /// The line has sunk, and the cursor runs along it until the text is there.
    private var waiting: some View {
        TimelineView(.animation(paused: isCalm)) { time in
            Canvas { canvas, size in
                draw(CGRect(x: 0, y: size.height / 2 + Self.tall / 2 - 2, width: size.width, height: 2), on: canvas, Ink.muted)
                let way = isCalm ? 1 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
                draw(CGRect(x: (size.width - 2) * way, y: size.height / 2 - 9, width: 2, height: 18), on: canvas)
            }
            .frame(width: max(40, Self.width(of: bar.line)), height: Self.height)
        }
    }

    private func draw(_ rect: CGRect, on canvas: GraphicsContext, _ color: Color = Ink.ink) {
        canvas.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
    }
}
