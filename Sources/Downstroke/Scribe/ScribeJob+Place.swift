import DictationKit
import Foundation

extension ScribeJob {
    /// Everything that can be read where somebody talks. What they say comes in later.
    init(at place: Place) async {
        let kind = PlaceKind(place)
        // Other apps answer when they like, so nobody waits for them on the main thread.
        let (open, marked) = await Task.detached {
            (OpenText.read(place, isChat: kind == .chat), place.field == .noField ? OpenText.selection(in: place) : "")
        }.value
        self.init(said: "", app: place.app, window: place.window, kind: kind.rawValue,
                  canWrite: place.field != .noField, selection: marked, open: open, facts: Self.knownFacts, style: Self.style(for: kind))
        if case .text(let before, let selection, let after) = place.field { (self.before, self.selection, self.after) = (before ?? "", selection, after ?? "") }
    }

    /// The page about how the person writes in such a place. They can change it at any time, so it is read for every order. Empty when
    /// there is none.
    static func style(for kind: PlaceKind, in folder: URL = Archive.standardFolder.appending(path: "style")) -> String {
        let page: String? = switch kind {
        case .chat: "chat"
        case .mail: "mail"
        case .prompt, .promptInTerminal: "prompt"
        case .text: "other"
        case .code, .shell: nil
        }
        return page.flatMap { try? String(contentsOf: folder.appending(path: "\($0).md"), encoding: .utf8) } ?? ""
    }

    /// The page about the person, which they can read and change. Clear Dive keeps one too.
    private static var knownFacts: String {
        ["Downstroke", "Clear Dive"].lazy
            .compactMap { try? String(contentsOf: .applicationSupportDirectory.appending(path: "\($0)/about me.txt"), encoding: .utf8) }.first ?? ""
    }
}
