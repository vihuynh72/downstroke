import SwiftUI
import UIKit

/// Light on black, as on the Mac.
enum Ink {
    static let ink = UIColor(red: 0.925, green: 0.910, blue: 0.875, alpha: 1), muted = UIColor(red: 0.64, green: 0.62, blue: 0.58, alpha: 1)
    static let raised = UIColor(white: 0.235, alpha: 1), low = UIColor(white: 0.14, alpha: 1), pressed = UIColor(white: 0.42, alpha: 1), faint = UIColor(white: 0.4, alpha: 1)
}

@MainActor @Observable
final class KeyboardModel {
    enum State: Equatable {
        case idle, opening, listening, working
        /// Nobody listens, and the words wait.
        case kept
        case trouble(String)
        var isListening: Bool { self == .opening || self == .listening }
    }

    var state = State.idle
    /// What was understood so far.
    var words = ""
    var canUndo = false
    var showsGlobe = true
    var page = Board.Page.letters
    var shift = Board.Shift.off
    /// Keys beside the space bar, and the sign on the return key.
    var extra: [String] = []
    var enter = "return"
    /// How loud the last moments were, from 0 to 1, the newest at the end.
    private(set) var levels = [Float](repeating: 0, count: 36)
    /// Whether it listens as soon as the keyboard comes up. That saves a tap.
    var startsAtOnce = UserDefaults.standard.bool(forKey: "startsAtOnce") { didSet { UserDefaults.standard.set(startsAtOnce, forKey: "startsAtOnce") } }
    @ObservationIgnored var onAct: (KeysView.Act) -> Void = { _ in }
    @ObservationIgnored var onTalk: () -> Void = {}
    @ObservationIgnored var onDone: () -> Void = {}
    @ObservationIgnored var onCancel: () -> Void = {}
    @ObservationIgnored var onUndo: () -> Void = {}

    func hear(_ level: Float) { levels = levels.dropFirst() + [min(1, level * 9)] }
}

/// A keyboard like any other, with one large button above the letters. While somebody talks, their words take the place of the keys.
struct KeyboardView: View {
    static let height = 284.0
    let model: KeyboardModel

    var body: some View {
        ZStack {
            VStack(spacing: 4) {
                bar.frame(height: 52).padding(.horizontal, 6)
                Keys(model: model)
            }
            .padding(.vertical, 6)
            .opacity(isTalking ? 0 : 1).allowsHitTesting(!isTalking).accessibilityHidden(isTalking)
            if isTalking { talk }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black).environment(\.colorScheme, .dark)
    }

    private var isTalking: Bool { model.state.isListening || model.state == .working || model.state == .kept }

    private var bar: some View {
        HStack(spacing: 6) {
            small(model.startsAtOnce ? "bolt.fill" : "bolt.slash", "Listen as soon as the keyboard opens", isOn: model.startsAtOnce) { model.startsAtOnce.toggle() }
                .accessibilityValue(model.startsAtOnce ? "on" : "off")
            Button { model.onTalk() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "mic.fill").font(.system(size: 20))
                    if case .trouble(let why) = model.state {
                        Text(why).font(.system(size: 15, weight: .medium)).lineLimit(2).minimumScaleFactor(0.9)
                    } else {
                        Text("Talk").font(.system(size: 20, weight: .semibold))
                    }
                }
                .foregroundStyle(.black).padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(Ink.ink), in: .rect(cornerRadius: 14))
            }
            .buttonStyle(Press()).accessibilityLabel("Talk")
            if model.canUndo { small("arrow.uturn.backward", "Take it back", isOn: true) { model.onUndo() } }
        }
    }

    private var talk: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(model.words.isEmpty ? (model.state == .listening ? "Say it" : "One moment") : model.words)
                    .font(.system(size: 20)).foregroundStyle(Color(model.words.isEmpty ? Ink.muted : Ink.ink))
                    .lineLimit(4).truncationMode(.head).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, 8)
                small("xmark", "Throw it away", isOn: true) { model.onCancel() }
            }
            .padding(.leading, 8)
            if model.state == .kept { kept } else { wave }
        }
        .padding(10)
    }

    /// Somebody was away, or a call came in between.
    private var kept: some View {
        HStack(spacing: 10) {
            ForEach([("mic.fill", "Go on", false), ("checkmark", "Done", true)], id: \.1) { icon, name, isDone in
                Button { isDone ? model.onDone() : model.onTalk() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                        Text(name).font(.system(size: 20, weight: .semibold))
                    }
                    .foregroundStyle(isDone ? .black : Color(Ink.ink)).frame(maxWidth: .infinity).frame(height: 118)
                    .background(Color(isDone ? Ink.ink : Ink.raised), in: .rect(cornerRadius: 20))
                }
                .buttonStyle(Press())
            }
        }
    }

    private var wave: some View {
        Button { model.onTalk() } label: {
            HStack(spacing: 16) {
                if model.state == .listening {
                    HStack(spacing: 3.5) {
                        ForEach(model.levels.indices, id: \.self) { Capsule().frame(width: 3.5, height: 5 + 44 * Double(model.levels[$0])) }
                    }
                    .animation(.linear(duration: 0.06), value: model.levels)
                    Image(systemName: "checkmark").font(.system(size: 26, weight: .semibold))
                } else {
                    ProgressView().tint(Color(Ink.ink))
                }
            }
            .foregroundStyle(Color(Ink.ink)).frame(maxWidth: .infinity).frame(height: 118).background(Color(Ink.raised), in: .rect(cornerRadius: 20))
        }
        .buttonStyle(Press()).disabled(model.state == .working).accessibilityLabel("Done")
    }

    private func small(_ icon: String, _ name: String, isOn: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Color(isOn ? Ink.ink : Ink.muted)).frame(width: 46, height: 46).contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(name)
    }

    private struct Press: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
    }
}
