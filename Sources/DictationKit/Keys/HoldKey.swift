import Foundation

/// What is to become of the words that are said.
public enum Mode: Sendable {
    /// They are written down.
    case dictate
    /// They tell what to write, to change or to answer.
    case scribe
}

/// What the keys ask for.
public enum KeySign: Equatable, Sendable {
    /// Listen from this moment on.
    case begin(Mode)
    /// What is being said is meant for this mode after all.
    case change(Mode)
    /// Go on without the key, until it is pressed again.
    case lock
    /// Everything has been said.
    case finish
    /// Throw away what was heard. It also comes for Escape when nobody is heard, so that a text that is still being written
    /// can be stopped.
    case cancel
}

/// Decides what the talk key means: hold it and talk, or press it twice and talk with free hands. Times are in seconds.
public struct HoldKey: Sendable {
    /// Of all keys but the talk key, only going down counts.
    public enum Event: Sendable {
        /// The talk key goes down.
        case press(withControl: Bool)
        /// The talk key comes up.
        case release
        case control
        /// A key that does something. Shift, Command and the like do nothing by themselves.
        case other(withControl: Bool)
        case escape
        /// Time has passed, and this is what macOS says about the talk key.
        case look(isHeld: Bool)
        /// Something other than a key ends it, such as a click, or the Mac going to sleep.
        case end(KeySign)
    }

    private enum State {
        case idle
        /// `isKnown` once macOS has said that the key is down, too.
        case held(since: TimeInterval, isKnown: Bool)
        /// It was pressed only for a moment, which means nothing without a second press.
        case tapped(at: TimeInterval)
        case handsFree
    }

    /// What is shorter is a tap.
    private static let shortestHold = 0.3
    /// How long the second press may wait after a tap.
    private static let longestGap = 0.35

    private var state = State.idle
    private var mode = Mode.dictate
    /// Whether it was the last press of Control that turned Scribe on.
    private var controlTurnedItOn = false

    public init() {}

    /// Whether somebody is heard right now.
    public var isListening: Bool { if case .idle = state { false } else { true } }

    /// Takes what has happened, and when.
    public mutating func take(_ event: Event, at time: TimeInterval) -> [KeySign] {
        if case .tapped(let end) = state, time - end > Self.longestGap { return stop(.cancel) + take(event, at: time) }
        switch (event, state) {
        case (.press(let withControl), .idle):
            state = .held(since: time, isKnown: false)
            mode = withControl ? .scribe : .dictate
            return [.begin(mode)]
        case (.press(let withControl), .tapped):
            state = .handsFree
            return [.lock] + (withControl ? take(.control, at: time) : [])
        case (.press, .handsFree):
            return stop(.finish)
        case (.release, .held(let start, _)):
            if time - start >= Self.shortestHold { return stop(.finish) }
            state = .tapped(at: time)
            return []
        case (.look(isHeld: true), .held(let start, _)):
            state = .held(since: start, isKnown: true)
            return []
        // The release got lost. macOS is only believed about a press that it has seen, because another app can make one up.
        case (.look(isHeld: false), .held(_, isKnown: true)):
            return take(.release, at: time)
        case (.control, _) where isListening:
            controlTurnedItOn = mode == .dictate
            mode = .scribe
            return controlTurnedItOn ? [.change(.scribe)] : []
        // Control + C and the like belong to typing.
        case (.other(withControl: true), .handsFree) where controlTurnedItOn:
            controlTurnedItOn = false
            mode = .dictate
            return [.change(.dictate)]
        case (.other, .held), (.other, .tapped), (.escape, _):
            return stop(.cancel)
        case (.end(let sign), _) where isListening:
            return stop(sign)
        default:
            return []
        }
    }

    private mutating func stop(_ sign: KeySign) -> [KeySign] {
        state = .idle
        return [sign]
    }
}
