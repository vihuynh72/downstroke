import DictationKit
import Foundation

extension ScribeJob {
    /// What somebody said, with everything that can be read where they said it. `last` is what was written there a moment ago.
    init(_ said: String, at place: Place, last: String) async {
        let kind = PlaceKind(place)
        // Other apps answer when they like, so nobody waits for them on the main thread.
        let (open, marked) = await Task.detached {
            (OpenText.read(place, isChat: kind == .chat), place.field == .noField ? OpenText.selection(in: place) : "")
        }.value
        self.init(said: said, app: place.app, window: place.window, kind: kind.rawValue,
                  canWrite: place.field != .noField, selection: marked, open: open, last: last, facts: Self.knownFacts)
        if case .text(let before, let selection, let after) = place.field { (self.before, self.selection, self.after) = (before ?? "", selection, after ?? "") }
    }

    /// The page about the person, which they can read and change. Clear Dive keeps one too.
    private static var knownFacts: String {
        ["openwhisper", "Clear Dive"].lazy
            .compactMap { try? String(contentsOf: .applicationSupportDirectory.appending(path: "\($0)/about me.txt"), encoding: .utf8) }.first ?? ""
    }
}
