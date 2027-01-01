import Foundation

/// What somebody wants to have written, and what there is to go by.
struct ScribeJob: Sendable {
    /// What they said. Only this is an order.
    var said: String
    /// The app in front and the title of its window.
    var app = "", window = ""
    /// What kind of place the cursor is in, in words the model understands: "chat", "mail", "prompt for an AI tool", the same with
    /// ", in a terminal", "code", "a plain shell" or "other".
    var kind = ""
    /// False where the selection cannot be changed: on a page, and in what a terminal has printed.
    var canWrite = true
    /// The text before and after the cursor.
    var before = "", after = ""
    var selection = ""
    /// What the window shows, such as the messages they answer.
    var open = ""
    /// What was written there last, if that was a moment ago.
    var last = ""
    /// What they have asked a moment ago, and the answer to it. Nil when something was written since.
    var answered: (question: String, answer: String)?
    /// What is known about the person, their people and their projects.
    var facts = ""
    /// How they write in this kind of place: rules, and a few examples.
    var style = ""

    /// So many letters of a page that the person keeps about themselves go along.
    static let longestPage = 5_000
    /// Of a longer selection the model sees only the beginning. To replace it would throw away the rest.
    static let longestSelection = 12_000

    /// What a change is about: what is selected or, when nothing is, what was written there last.
    var changeable: String? {
        guard canWrite, selection.count <= Self.longestSelection else { return nil }
        return [selection, last].first { !$0.allSatisfy(\.isWhitespace) }
    }

    /// Everything in one message. Each part stands between two tags with `mark` in them, a word that nobody can know beforehand. So
    /// a text on the screen cannot pretend to be another part.
    func message(mark: String = String(UInt32.random(in: 100_000_000 ... .max), radix: 36)) -> String {
        let isCut = selection.count > Self.longestSelection
        let parts: [(name: String, text: Substring)] = [
            ("facts", facts.prefix(Self.longestPage)), ("style", style.prefix(Self.longestPage)),
            ("place", "\(app)\n\(window)\n\(kind)\(canWrite ? "" : ". They can only read here.")"),
            ("open", open.prefix(8_000)), ("last", last[...]), ("answered", answered.map { "They: \($0.question)\nYou: \($0.answer)" } ?? ""),
            ("before", before.suffix(3_000)), ("after", after.prefix(1_000)),
            (isCut ? "beginning of a selection that is too long to be replaced" : "selection", selection.prefix(Self.longestSelection)),
            ("said", said[...]),
        ]
        return "The mark of this message is \(mark).\n" + parts.filter { !$0.text.allSatisfy(\.isWhitespace) }
            .map { "\n<\($0.name) \(mark)>\n\($0.text)\n</\($0.name) \(mark)>" }.joined(separator: "\n")
    }
}

/// What Scribe makes of an order.
struct ScribeAnswer: Equatable, Sendable {
    enum Kind: String {
        /// A new text for the cursor.
        case write
        /// The whole new version of `ScribeJob.changeable`.
        case replace
        /// Something they wanted to know. It is shown to them, and their text stays as it is.
        case answer
    }

    let kind: Kind, text: String
    /// Says that the small model in macOS had to write it, and why, in one line for the person. Nil when Claude did.
    var trouble: String?
}

extension ScribeAnswer {
    /// Reads what a model wrote: one of the three words on the first line, and then the text. Nil when there is no text.
    init?(_ whole: String, to job: ScribeJob) {
        let whole = whole.trimmingCharacters(in: .whitespacesAndNewlines), end = whole.firstIndex(of: "\n") ?? whole.endIndex
        // Without the word nobody knows where the text belongs, so it is only shown.
        let kind = Kind(rawValue: whole[..<end].filter(\.isLetter).lowercased())
        let text = (kind == nil ? whole : String(whole[end...])).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard kind == .replace, let old = job.changeable else {
            self.init(kind: kind == .write ? .write : .answer, text: text)
            return
        }
        // The spaces and empty lines around it belong to the text that it stands in.
        let start = old.prefix { $0.isWhitespace }, rest = old.reversed().prefix { $0.isWhitespace }.reversed()
        self.init(kind: .replace, text: start + text + String(rest))
    }
}
