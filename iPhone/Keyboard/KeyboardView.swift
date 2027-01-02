import SwiftUI
import UIKit

/// The colours of the keyboard of iOS, in light and in dark. What is behind the keys comes from iOS.
enum Ink {
    static let ink = of(.black, .white), muted = of(UIColor(white: 0.36, alpha: 1), UIColor(white: 0.72, alpha: 1)), faint = of(UIColor(white: 0.6, alpha: 1), UIColor(white: 0.5, alpha: 1))
    static let raised = of(.white, UIColor(white: 1, alpha: 0.2)), pressed = of(UIColor(white: 0.78, alpha: 1), UIColor(white: 1, alpha: 0.42))
    /// The letter above a finger covers other keys.
    static let bubble = of(.white, UIColor(white: 0.42, alpha: 1))
    /// On something that has the colour of the letters.
    static let paper = of(.white, .black)

    private static func of(_ light: UIColor, _ dark: UIColor) -> UIColor { UIColor { $0.userInterfaceStyle == .dark ? dark : light } }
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
    /// Shown for a moment where "Talk" stands.
    var learned: String?
    var showsGlobe = true
    var page = Board.Page.letters { didSet { if page == .emoji, oldValue != .emoji { sortEmoji() } } }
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

    /// Those that somebody has used last come first, the next time that the page opens.
    private(set) var emoji = Emoji.all
    private var recent = UserDefaults.standard.stringArray(forKey: "recentEmoji") ?? []

    func type(_ sign: String) {
        recent = Array(([sign] + recent.filter { $0 != sign }).prefix(24))
        UserDefaults.standard.set(recent, forKey: "recentEmoji")
        onAct(.press(.text(sign)))
    }

    func sortEmoji() { emoji = recent + Emoji.all.filter { !recent.contains($0) } }

    func hear(_ level: Float) { levels = levels.dropFirst() + [min(1, level * 9)] }
}

/// The keyboard that somebody knows from iOS, key by key, with a button to talk where that one has its suggestions. While somebody talks,
/// their words take the place of the keys.
struct KeyboardView: View {
    private static let bar = 50.0
    static let height = bar + Board.height
    let model: KeyboardModel

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                bar.frame(height: Self.bar).padding(.horizontal, 6)
                Keys(model: model).frame(height: Board.height).overlay(alignment: .top) { if model.page == .emoji { emoji } }
            }
            .opacity(isTalking ? 0 : 1).allowsHitTesting(!isTalking).accessibilityHidden(isTalking)
            if isTalking { talk }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isTalking: Bool { model.state.isListening || model.state == .working || model.state == .kept }

    private var bar: some View {
        HStack(spacing: 0) {
            small(model.startsAtOnce ? "bolt.fill" : "bolt.slash", "Listen as soon as the keyboard opens", isOn: model.startsAtOnce) { model.startsAtOnce.toggle() }
                .accessibilityValue(model.startsAtOnce ? "on" : "off")
            Button { model.onTalk() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill").font(.system(size: 17))
                    if case .trouble(let why) = model.state {
                        Text(why).font(.system(size: 15)).lineLimit(2).minimumScaleFactor(0.9)
                    } else {
                        Text(model.learned ?? "Talk").font(.system(size: 18, weight: .medium)).lineLimit(1)
                    }
                }
                .foregroundStyle(Color(Ink.ink)).padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 38)
                .background(Color(Ink.raised), in: .rect(cornerRadius: 19)).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .buttonStyle(Press()).accessibilityLabel("Talk")
            // The button stays where it is, whether or not there is something to take back.
            small("arrow.uturn.backward", "Take it back", isOn: true) { model.onUndo() }.opacity(model.canUndo ? 1 : 0).disabled(!model.canUndo)
        }
    }

    private var emoji: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(38), spacing: 2), count: 4), spacing: 4) {
                ForEach(model.emoji, id: \.self) { sign in
                    Button { model.type(sign) } label: { Text(sign).font(.system(size: 31)).frame(width: 42, height: 38) }.buttonStyle(Press())
                }
            }
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden).frame(height: 3 * Board.row)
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
                    .foregroundStyle(Color(isDone ? Ink.paper : Ink.ink)).frame(maxWidth: .infinity).frame(height: 118)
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
