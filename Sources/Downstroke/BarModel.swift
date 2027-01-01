import DictationKit
import Foundation
import Observation

/// What the bar shows.
@MainActor @Observable
final class BarModel {
    enum State: Equatable {
        case hidden
        /// It hears the person. `since` is there when they have let go of the key, and so need the time and a way to end it.
        case listening(isScribe: Bool, since: Date? = nil)
        case working(isScribe: Bool)
        /// One line about what went wrong, with a sign in front. A click on a button does something about it.
        case notice(String, sign: String, isButton: Bool = false)
        /// What Scribe has to say to the person. Their text is not touched.
        case answer(String)

        /// Whether a click means something here.
        var takesClicks: Bool {
            switch self {
            case .listening(_, _?), .notice(_, _, isButton: true), .answer: true
            default: false
            }
        }
    }

    private(set) var line = VoiceLine()
    /// When the line was last added to, so that the newest stroke can grow.
    private(set) var time = Date.distantPast
    var state = State.hidden { didSet { if state != oldValue { follow(oldValue) } } }

    private let meter: VoiceMeter
    @ObservationIgnored private var writing: Task<Void, Never>?

    init(meter: VoiceMeter) { self.meter = meter }

    /// Writes while it listens.
    private func follow(_ old: State) {
        guard case .listening = state else {
            writing?.cancel()
            writing = nil
            return
        }
        guard writing == nil else { return }
        line = VoiceLine()
        writing = Task { [weak self] in
            while !Task.isCancelled, let self {
                let now = Date.now
                write(meter.level(at: now.timeIntervalSinceReferenceDate), at: now)
                try? await Task.sleep(for: .seconds(1 / VoiceLine.rate))
            }
        }
    }

    func write(_ level: Double, at now: Date) {
        let before = line.strokes
        line.add(level)
        if line.strokes != before { time = now }
    }
}
