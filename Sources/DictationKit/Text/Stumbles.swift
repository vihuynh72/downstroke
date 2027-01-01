/// Takes out what somebody says twice while they look for the next word: "the the", and "I want to, I want to go".
enum Stumbles {
    static func removed(from text: String) -> String {
        var words = text.split(separator: " ").map { (text: String($0), plain: $0.lowercased().replacing("’", with: "'").filter { $0.isLetter || $0.isNumber || $0 == "'" }) }
        var i = 0
        while i < words.count {
            guard let count = stumble(at: i, in: words) else { i += 1; continue }
            // What comes now begins the sentence instead.
            let next = words[i + count].text
            if words[i].text.first?.isUppercase == true { words[i + count].text = next.prefix(1).uppercased() + next.dropFirst() }
            words.removeSubrange(i..<i + count)
        }
        return words.map(\.text).joined(separator: " ")
    }

    /// How many words from here on were only a start.
    private static func stumble(at i: Int, in words: [(text: String, plain: String)]) -> Int? {
        func isSame(_ a: Int, _ b: Int) -> Bool { b < words.count && !words[a].plain.isEmpty && words[a].plain == words[b].plain }
        /// "Fe" that becomes "feels".
        func isBroken(_ a: Int, _ b: Int) -> Bool {
            let (a, b) = (words[a].plain, words[b].plain)
            return (1...3).contains(a.count) && b.count > a.count && b.hasPrefix(a) && !CommonWords.contains(a)
        }
        /// Whether the sentence may go on behind it. Nobody ends one with "the", even if there was a pause.
        func isOpen(_ i: Int) -> Bool { !".?!:;)\"".contains(words[i].text.last!) || words[i].text.last == "." && unfinished.contains(words[i].plain) }
        for count in stride(from: 8, through: 1, by: -1) where i + 2 * count <= words.count {
            let end = i + count
            guard (i..<end - 1).allSatisfy({ isSame($0, $0 + count) }), isSame(end - 1, end - 1 + count) || count > 1 && isBroken(end - 1, end - 1 + count), (i..<end).allSatisfy(isOpen) else { continue }
            if count == 1 { return doubled.contains(words[i].plain) ? 1 : nil }
            // "Again and again and again", "thank you, thank you", "New York, New York" and "12 34 12 34" are meant like that.
            let isAChain = i > 0 && isSame(i - 1, end - 1) || isSame(i, end + count), isAName = words[i..<end].allSatisfy { $0.text.first!.isUppercase }
            let isAStart = words[i..<end].contains { CommonWords.small.contains($0.plain) } && words[i].plain != "thank" && end + count < words.count && isOpen(end + count - 1)
            return isAChain || isAName || !isAStart ? nil : count
        }
        // "We need a, we need the other one" breaks off, and begins again with the same two words.
        for end in i + 2..<max(i + 2, min(i + 7, words.count - 2)) where isSame(i, end + 1) && isSame(i + 1, end + 2) {
            if unfinished.contains(words[end].plain), !words[end].text.last!.isLetter, (i...end).allSatisfy(isOpen) { return end - i + 1 }
        }
        return nil
    }

    /// Words that nobody says twice in a row on purpose. "That that", "had had" and "log in in the browser" are right.
    private static let doubled: Set = ["the", "a", "an", "and", "but", "or", "because", "if", "when", "to", "of", "for", "with", "from", "at", "by", "as", "i", "we", "they",
                                       "he", "she", "my", "your", "our", "their", "can", "could", "would", "should", "i'm", "i'll", "i've", "i'd", "we're", "we'll", "they're",
                                       "you're", "it's", "he's", "she's", "there's"]
    /// Words that a sentence does not end with.
    private static let unfinished: Set = ["the", "a", "an", "and", "but", "or", "because", "if", "to", "of", "for", "with", "from", "at", "by", "as", "i", "we", "they", "he", "she",
                                          "my", "your", "our", "their", "is", "are", "was", "were", "i'm", "we're", "it's"]
}
