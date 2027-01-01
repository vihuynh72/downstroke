/// Takes out what somebody says twice while they look for the next word: "the the", "I want to, I want to go" and "it, like, it works".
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
        // The comma that an "um" has left behind: "And, find out why." In "and, if you want, call me" there is another one.
        for i in words.indices.dropLast() where ["and", "but", "or"].contains(words[i].plain) && words[i].text.hasSuffix(",") {
            let next = words[(i + 1)...].prefix(6).prefix { !".?!;:".contains($0.text.last!) }
            if !next.contains(where: { $0.text.hasSuffix(",") }) { words[i].text.removeLast() }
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
        /// Where a part of a sentence begins. Behind that an "it, it" is a stumble, and in "if you click it, it opens" both are needed.
        let isABeginning = i == 0 || !words[i - 1].text.last!.isLetter || openers.contains(words[i - 1].plain)
        for count in stride(from: 8, through: 1, by: -1) where i + 2 * count <= words.count {
            let end = i + count, again = end + aside(at: end, in: words)
            guard (i..<end - 1).allSatisfy({ isSame($0, $0 + again - i) }), isSame(end - 1, end - 1 + again - i) || count > 1 && again + count <= words.count && isBroken(end - 1, end - 1 + again - i),
                  (i..<end).allSatisfy(isOpen) else { continue }
            // "That is what it is for. For example, ..." are two sentences.
            if count == 1 { return words[i].text.last != "." && (doubled.contains(words[i].plain) || isABeginning && openers.union(beginnings).contains(words[i].plain)) ? again - i : nil }
            // "Again and again and again", "thank you, thank you", "New York, New York" and "12 34 12 34" are meant like that.
            let isAChain = i > 0 && isSame(i - 1, end - 1) || isSame(i, again + count), isAName = words[i..<end].allSatisfy { $0.text.first!.isUppercase }
            let isAStart = words[i..<end].contains { CommonWords.small.contains($0.plain) } && words[i].plain != "thank" && again + count < words.count && isOpen(again + count - 1)
            return isAChain || isAName || !isAStart ? nil : again - i
        }
        // "We need a, we need the other one" breaks off, and begins again with the same two words.
        for end in i + 2..<max(i + 2, min(i + 7, words.count - 2)) where isSame(i, end + 1) && isSame(i + 1, end + 2) {
            if unfinished.contains(words[end].plain), !words[end].text.last!.isLetter, (i...end).allSatisfy(isOpen) { return end - i + 1 }
        }
        // "I think it is, no, wait. I am sure that it is ..."
        if i == 0 || ".?!".contains(words[i - 1].text.last!), let end = words[i...].firstIndex(where: { ".?!".contains($0.text.last!) }), end + 1 < words.count {
            let said = words[i...end].reversed().drop { ["no", "wait"].contains($0.plain) }
            if said.count < end - i + 1, let last = said.first, last.text.hasSuffix(","), unfinished.contains(last.plain) { return end - i + 1 }
        }
        return nil
    }

    /// How many words there are only to win time: "it, like, it works", and "the, you know, the button".
    private static func aside(at i: Int, in words: [(text: String, plain: String)]) -> Int {
        guard i > 0, i < words.count, words[i - 1].text.hasSuffix(",") else { return 0 }
        if words[i].plain == "like", words[i].text.hasSuffix(",") { return 1 }
        return i + 1 < words.count && ["you know", "i mean"].contains("\(words[i].plain) \(words[i + 1].plain)") && words[i + 1].text.hasSuffix(",") ? 2 : 0
    }

    /// Words that nobody says twice in a row on purpose. "That that", "had had" and "log in in the browser" are right.
    private static let doubled: Set = ["the", "a", "an", "and", "but", "or", "because", "if", "when", "to", "of", "for", "with", "from", "at", "by", "as", "i", "we", "they",
                                       "he", "she", "my", "your", "our", "their", "can", "could", "would", "should", "i'm", "i'll", "i've", "i'd", "we're", "we'll", "they're",
                                       "you're", "it's", "he's", "she's", "there's", "that's"]
    /// Words that go on with a sentence, and those that often begin what comes then.
    private static let openers: Set = ["and", "but", "or", "because", "if", "when", "so", "that", "now", "then", "while", "since"]
    private static let beginnings: Set = ["it", "you", "this", "there", "what", "how", "is", "in", "on", "do", "don't", "just", "maybe"]
    /// Words that a sentence does not end with.
    private static let unfinished: Set = ["the", "a", "an", "and", "but", "or", "because", "if", "to", "of", "for", "with", "from", "at", "by", "as", "i", "we", "they", "he", "she",
                                          "my", "your", "our", "their", "is", "are", "was", "were", "i'm", "we're", "it's"]
}
