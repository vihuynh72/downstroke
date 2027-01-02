import Foundation

/// Makes what was heard into what the person meant to write: names right, false starts gone, corrections carried out. Apart from that
/// every word is their own.
public actor Tidy {
    private let proofreader = Proofreader()
    /// How the person writes, counted in their own texts. There are only numbers in it.
    private let habits: URL

    public init(habits: URL = Archive.standardFolder.appending(path: "style/habits.json")) { self.habits = habits }

    /// Loads the model that macOS has built in, which takes about a second. Nobody has to wait for it, so call it when somebody begins to talk.
    public func getReady() async {
        await proofreader.getReady()
        // The dictionary and the word classes take a moment the first time too.
        _ = Fit.isKnown("word") && Grammar.tags(of: "A word.").isEmpty
    }

    /// `limit` is how long it may take. A correction that takes longer stays as it was said, and nil waits for all of them.
    /// Call it while somebody talks with all that they have said so far. What was corrected once is not asked again, so in the end only
    /// the last words are left to do.
    public func tidied(_ heard: String, for kind: PlaceKind, names: SoundAlikes, within limit: Duration? = nil) async -> String {
        let end = limit.map { ContinuousClock.now + $0 }
        var text = ""
        for part in Breaks.split(names.corrected(heard)) {
            let tidy = kind == .shell || kind == .code ? part.text : await tidied(part.text, until: end)
            text += text.last?.isNewline == true ? tidy.prefix(1).uppercased() + tidy.dropFirst() : tidy
            // In a terminal a line that ends is sent, or hidden.
            text += kind == .shell || kind == .promptInTerminal ? part.end.isEmpty ? "" : " " : part.end
        }
        if kind == .shell || kind == .code { return Self.verbatim(text, in: kind, names: names) }
        return switch kind {
        case .mail: Letter.laidOut(text)
        case .chat: endedLikeTheirs(text)
        default: text
        }
    }

    /// A speech model puts a full stop behind every text, and most people put none behind a message: "Yes." reads cold.
    private func endedLikeTheirs(_ text: String) -> String {
        guard text.hasSuffix("."), !text.hasSuffix(".."), !text.hasSuffix("etc."), !text.contains(#/\b(\p{L}\.){2,}$/#) else { return text }
        // Read every time, because the person can change it, and it is small.
        let counted = (try? Data(contentsOf: habits)).flatMap { try? JSONDecoder().decode([String: [String: Double]].self, from: $0) }
        // As long as nobody has counted, only a single sentence goes without.
        let isWithout = counted?["chat"]?["endsWithStop"].map { $0 < 1 / 3 } ?? !text.contains(#/[.?!]\s|\n/#)
        return isWithout ? String(text.dropLast()) : text
    }

    private func tidied(_ text: String, until end: ContinuousClock.Instant?) async -> String {
        var tidy = ""
        for piece in SpokenCorrections.pieces(of: Stumbles.removed(from: Fillers.removed(from: text))) {
            guard piece.mayBeWrong else { tidy += piece.text; continue }
            // The model does not care for the space behind it.
            let space = String(piece.text.reversed().prefix(while: \.isWhitespace).reversed()), said = String(piece.text.dropLast(space.count))
            if let plain = PlainCorrections.carriedOut(said) { tidy += plain + space } else { tidy += await proofreader.corrected(said, until: end) + space }
        }
        return tidy
    }

    /// Without the capital letter and the full stop that a speech model puts around every sentence.
    private static func verbatim(_ text: String, in kind: PlaceKind, names: SoundAlikes) -> String {
        let text = text.hasSuffix(".") && !text.hasSuffix("..") ? String(text.dropLast()) : text, word = text.prefix { !$0.isWhitespace }
        // Commands are small, whatever they are called. In code a name keeps its capital letter.
        guard word != "I", !word.hasPrefix("I'"), !word.dropFirst().contains(where: \.isUppercase), kind == .shell || !names.stand(atTheStartOf: text) else { return text }
        return text.prefix(1).lowercased() + text.dropFirst()
    }
}
