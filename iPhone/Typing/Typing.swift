/// What a keyboard does by itself while somebody types.
public enum Typing {
    /// Whether the next letter begins a sentence. Nil stands for a field that does not say what is in it.
    public static func beginsASentence(after before: String?) -> Bool {
        guard let before, let last = before.last, !last.isNewline, !before.allSatisfy(\.isWhitespace) else { return true }
        guard last.isWhitespace, let end = before.last(where: { !$0.isWhitespace && !"\"'”’)".contains($0) }) else { return false }
        return ".?!".contains(end)
    }

    /// Whether a second space means a full stop.
    public static func isFullStop(after before: String?) -> Bool {
        guard let before, before.last == " ", let end = before.dropLast().last else { return false }
        return end.isLetter || end.isNumber || ")\"'”’%".contains(end)
    }

    /// How many letters go when a whole word is deleted, with the spaces behind it.
    public static func lengthOfTheLastWord(in before: String?) -> Int {
        guard let before, !before.isEmpty else { return 1 }
        let spaces = before.reversed().prefix(while: \.isWhitespace).count
        return spaces + before.dropLast(spaces).reversed().prefix { !$0.isWhitespace }.count
    }
}
