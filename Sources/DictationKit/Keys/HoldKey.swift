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
    /// Write the last text once more.
    case again
}

/// Decides what the talk key means, alone or with Control: hold it and talk, or tap it twice and talk with free hands. Times are
/// in seconds.
public struct HoldKey: Sendable {
    public enum Event: Sendable {
        /// The talk key goes down.
        case press(withControl: Bool)
        /// The talk key comes up.
        case release
        case control(isDown: Bool)
        /// A key that does something goes down. Shift, Command and the like do nothing by themselves.
        case other(withControl: Bool)
        case escape
        /// Time has passed, and this is what macOS says about the talk key.
        case look(isHeld: Bool)
        /// Something other than a key ends it, such as a click, or the Mac going to sleep.
        case end(KeySign)
        /// Control and Command were pressed and let go, and nothing else.
        case again
    }

    private enum State {
        case idle
        /// `isKnown` once macOS has said that the key is down, too. `isSecond` right after a tap.
        case held(since: TimeInterval, isKnown: Bool, isSecond: Bool)
        /// It was pressed only for a moment, which means nothing without a second press.
        case tapped(at: TimeInterval)
        case handsFree
    }

    /// The presses of Control while the talk key stays down.
    private struct Taps {
        private var start: TimeInterval?, lastEnd = -TimeInterval.infinity, isSecond = false

        mutating func press(at time: TimeInterval) { (start, isSecond) = (time, time - lastEnd <= longestGap) }

        /// Whether this was the second of two taps.
        mutating func release(at time: TimeInterval) -> Bool {
            guard let start else { return false }
            let isTap = time - start < shortestHold
            (self.start, lastEnd) = (nil, isTap ? time : -.infinity)
            return isTap && isSecond
        }
    }

    /// What is shorter is a tap.
    private static let shortestHold = 0.3
    /// How long the second press may wait after a tap.
    private static let longestGap = 0.35

    private var state = State.idle
    private var mode = Mode.dictate
    private var control = Taps()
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
            state = .held(since: time, isKnown: false, isSecond: false)
            mode = withControl ? .scribe : .dictate
            control = Taps()
            if withControl { control.press(at: time) }
            return [.begin(mode)]
        // How long it lasts decides what it is.
        case (.press(let withControl), .tapped):
            state = .held(since: time, isKnown: false, isSecond: true)
            control = Taps()
            return withControl ? take(.control(isDown: true), at: time) : []
        case (.press, .handsFree):
            return stop(.finish)
        case (.release, .held(let start, _, let isSecond)):
            // It can come up just before Control, which was tapped twice while it was down.
            if control.release(at: time) { return lock() }
            if time - start >= Self.shortestHold { return stop(.finish) }
            if isSecond { return lock() }
            state = .tapped(at: time)
            return []
        case (.control(isDown: false), .held):
            return control.release(at: time) ? lock() : []
        // The pause between two presses of both keys begins when the later one has come up.
        case (.control(isDown: false), .tapped):
            state = .tapped(at: time)
            return []
        case (.look(isHeld: true), .held(let start, _, let isSecond)):
            state = .held(since: start, isKnown: true, isSecond: isSecond)
            return []
        // The release got lost. macOS is only believed about a press that it has seen, because another app can make one up.
        case (.look(isHeld: false), .held(_, isKnown: true, _)):
            return take(.release, at: time)
        case (.control(isDown: true), _) where isListening:
            control.press(at: time)
            switch state {
            // Two keys that are pressed together are one press, which begins with the later one.
            case .held(let start, let isKnown, let isSecond) where time - start < Self.shortestHold:
                state = .held(since: time, isKnown: isKnown, isSecond: isSecond)
            // The second press has begun, and the talk key follows.
            case .tapped: state = .tapped(at: time)
            default: break
            }
            controlTurnedItOn = mode == .dictate
            mode = .scribe
            return controlTurnedItOn ? [.change(.scribe)] : []
        // Control + C and the like belong to typing.
        case (.other(withControl: true), .handsFree) where controlTurnedItOn:
            controlTurnedItOn = false
            mode = .dictate
            return [.change(.dictate)]
        // At first it is a shortcut. Later it is a slip, which must not throw away what was said.
        case (.other, .held(let start, _, _)):
            return time - start < Self.shortestHold ? stop(.cancel) : []
        case (.other, .tapped), (.escape, _):
            return stop(.cancel)
        case (.end(let sign), _) where isListening:
            return stop(sign)
        case (.again, .idle):
            return [.again]
        default:
            return []
        }
    }

    private mutating func lock() -> [KeySign] {
        state = .handsFree
        return [.lock]
    }

    private mutating func stop(_ sign: KeySign) -> [KeySign] {
        state = .idle
        return [sign]
    }
}
