import SwiftUI

/// A small black capsule with the voice of the person in it. It keeps its size while somebody talks, so nothing jumps.
struct BarView: View {
    let bar: BarModel

    static let height = 36.0

    var body: some View {
        HStack(alignment: isAnswer ? .top : .center, spacing: 10) {
            switch bar.state {
            case .hidden: EmptyView()
            case .listening(let isScribe, let since):
                if isScribe { sign("pencil") }
                Wave(meter: bar.meter)
                if let since {
                    TimelineView(.periodic(from: since, by: 1)) { time in
                        Text(Duration.seconds(max(0, time.date.timeIntervalSince(since))), format: .time(pattern: .minuteSecond)).font(Ink.number)
                    }
                    .foregroundStyle(Ink.muted)
                    stop
                }
            case .working(let isScribe):
                if isScribe { sign("pencil") }
                Wave(meter: bar.meter, isWorking: true)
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
        .padding(.leading, 16)
        .padding(.trailing, isHandsFree ? 7 : 16)
        .padding(.vertical, isAnswer ? 12 : 0)
        .frame(minHeight: Self.height)
        .background(Ink.ground, in: shape)
        .overlay(shape.strokeBorder(Ink.hairline))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        .opacity(bar.state == .hidden ? 0 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    private var isAnswer: Bool { if case .answer = bar.state { true } else { false } }

    private var isHandsFree: Bool { if case .listening(_, _?) = bar.state { true } else { false } }

    /// An answer can have many lines.
    private var shape: some InsettableShape { RoundedRectangle(cornerRadius: Self.height / 2, style: .circular) }

    /// The whole bar can be clicked then, and this says so.
    private var stop: some View {
        RoundedRectangle(cornerRadius: 2).fill(Ink.ground).frame(width: 8, height: 8).frame(width: 22, height: 22).background(Ink.ink, in: .circle)
    }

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
}
