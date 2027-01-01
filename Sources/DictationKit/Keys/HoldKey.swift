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
        case other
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
        /// How it was locked decides the mode. From then on Control is a key like any other, and people type.
        case handsFree
        /// The talk key is down again with free hands. That ends it, unless another key makes it a shortcut.
        case ending(since: TimeInterval)
    }

    /// The presses of Control while the talk key stays down.
    private struct Taps {
        private var start: TimeInterval?, isSecond = false
        /// The last press, when it was a tap.
        private(set) var last: (start: TimeInterval, end: TimeInterval)?

        mutating func press(at time: TimeInterval) {
            (start, isSecond) = (time, last.map { time - $0.end <= longestGap } ?? false)
        }

        /// Whether this was the second of two taps.
        mutating func release(at time: TimeInterval) -> Bool {
            guard let start else { return false }
            self.start = nil
            last = time - start < shortestHold ? (start, time) : nil
            return last != nil && isSecond
        }
    }

    /// What is shorter is a tap.
    private static let shortestHold = 0.3
    /// How long the second press may wait after a tap.
    private static let longestGap = 0.35
    /// Who wants Scribe presses Control together with the talk key. Later it is a slip, like any other key.
    private static let latestControl = 1.0
    /// Nobody talks for that long. They were called away, and everything in the room would be recorded.
    private static let longestTalk = 15 * 60.0

    private var state = State.idle
    private var mode = Mode.dictate
    private var control = Taps()
    /// Whether Control belongs to the press that lasts.
    private var hasControl = false
    /// When somebody began to talk.
    private var beginning: TimeInterval = 0

    public init() {}

    /// Whether somebody is heard right now.
    public var isListening: Bool { if case .idle = state { false } else { true } }

    /// Takes what has happened, and when.
    public mutating func take(_ event: Event, at time: TimeInterval) -> [KeySign] {
        if case .look = event, isListening, time - beginning >= Self.longestTalk { return stop(.cancel) }
        if case .tapped(let end) = state, time - end > Self.longestGap {
            // The second press was in time, and macOS only tells of it late.
            if case .look(isHeld: true) = event { return [] }
            return stop(.cancel) + take(event, at: time)
        }
        switch (event, state) {
        case (.press(let withControl), .idle):
            state = .held(since: time, isKnown: false, isSecond: false)
            (mode, control, hasControl, beginning) = (withControl ? .scribe : .dictate, Taps(), withControl, time)
            if withControl { control.press(at: time) }
            return [.begin(mode)]
        // How long it lasts decides what it is.
        case (.press(let withControl), .tapped):
            state = .held(since: time, isKnown: false, isSecond: true)
            (control, hasControl) = (Taps(), false)
            return withControl ? take(.control(isDown: true), at: time) : []
        case (.press, .handsFree):
            state = .ending(since: time)
            return []
        case (.release, .ending):
            return stop(.finish)
        case (.release, .held(let start, _, let isSecond)):
            // It can come up just before Control, which was tapped twice while it was down.
            if control.release(at: time) { return lock() }
            // Two keys are pressed for as long as both are down, and the talk key may take its time to come up after Control.
            let isLate = control.last.map { $0.start == start && time - $0.end < Self.shortestHold } ?? false
            if time - start >= Self.shortestHold, !isLate { return settle() + stop(.finish) }
            if isSecond { return lock() }
            state = .tapped(at: time)
            return []
        case (.control(isDown: true), .held(let start, let isKnown, let isSecond)):
            guard time - start < Self.latestControl else { return [] }
            control.press(at: time)
            hasControl = true
            // Two keys that are pressed together are one press, which begins with the later one.
            if time - start < Self.shortestHold { state = .held(since: time, isKnown: isKnown, isSecond: isSecond) }
            return turnToScribe()
        // The second press has begun, and the talk key follows.
        case (.control(isDown: true), .tapped):
            state = .tapped(at: time)
            return turnToScribe()
        case (.control(isDown: false), .held):
            return control.release(at: time) ? lock() : []
        // The pause between two presses of both keys begins when the later one has come up.
        case (.control(isDown: false), .tapped):
            state = .tapped(at: time)
            return []
        // The release got lost. macOS is only believed about a press that it has seen, because another app can make one up.
        case (.look(isHeld: false), .held(_, isKnown: true, _)):
            return take(.release, at: time)
        case (.look(let isHeld), .held(let start, let isKnown, let isSecond)):
            state = .held(since: start, isKnown: isKnown || isHeld, isSecond: isSecond)
            return time - start < Self.shortestHold ? [] : settle()
        case (.look, .ending(let start)) where time - start >= Self.shortestHold:
            return stop(.finish)
        // A MacBook has no other keys for page down and the like.
        case (.other, .ending):
            state = .handsFree
            return []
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

    /// A hold decides for itself. Control in the touch before it was a slip, when the hold comes without.
    private mutating func settle() -> [KeySign] {
        guard mode == .scribe, !hasControl else { return [] }
        mode = .dictate
        return [.change(.dictate)]
    }

    private mutating func turnToScribe() -> [KeySign] {
        defer { mode = .scribe }
        return mode == .scribe ? [] : [.change(.scribe)]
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
