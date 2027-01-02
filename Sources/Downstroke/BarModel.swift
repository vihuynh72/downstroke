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

    var state = State.hidden
    let meter: VoiceMeter

    init(meter: VoiceMeter) { self.meter = meter }
}
