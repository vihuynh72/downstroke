import Foundation

/// What somebody corrects while they talk: "at three, no, four".
enum SpokenCorrections {
    /// How a correction begins, behind a comma or a full stop. "No matter", "wait for me" and "sorry for the delay" are something else.
    private static let marker = #/(?i)[,.;:?!]\s+(?:oh,?\s+)?(?:no(?!\s+(?:matter|idea|rush|problem|need|one|longer|more|way|doubt|question|worries|thanks)\b)|wait(?!\s+(?:for|until|till)\b)|sorry(?!\s+(?:for|about)\b)|actually|rather|correction|scratch that|i meant?|or rather|make that|make it)\b/#
    private static let word = #/[\p{L}\p{N}]+(?:['’.,:][\p{L}\p{N}]+)*/#

    private static func words(_ text: some StringProtocol) -> [String] {
        String(text).matches(of: word).map { $0.output.lowercased().replacing("’", with: "'") }
    }

    /// Words that lead over to what somebody meant, and say nothing themselves.
    private static let between: Set = ["no", "wait", "sorry", "actually", "rather", "correction", "i", "mean", "meant", "or", "make", "that", "it", "oh", "scratch", "let's"]

    /// The text in pieces, and whether somebody may correct themselves in one. A piece is as short as that allows, because nobody may
    /// touch the rest.
    static func pieces(of text: String) -> [(text: String, mayBeWrong: Bool)] {
        var pieces: [(text: String, mayBeWrong: Bool)] = [], rest = text[...]
        while !rest.isEmpty {
            let end = rest.firstMatch(of: #/[.?!]\s+|\n+/#)?.range.upperBound ?? rest.endIndex, piece = String(rest[..<end])
            rest = rest[end...]
            if let last = pieces.last, !last.text.hasSuffix("\n"), corrects(piece, last.text) { pieces[pieces.count - 1] = (last.text + piece, true) } else {
                // There is something before it and something behind it, and "There is no time, sorry." and "No, no, that is fine." are only asides.
                let isOne = piece.matches(of: marker).contains { !words(piece[$0.range.upperBound...]).allSatisfy(between.contains) && !words(piece[..<$0.range.lowerBound]).allSatisfy(between.contains) }
                pieces.append((piece, isOne))
            }
        }
        return pieces
    }

    /// Whether a sentence corrects the one before it. "Actually, it works" begins something new. But "Actually, no, ..." does not, "Sorry,
    /// four" is too short for that, and "Sorry, for the lexer" begins with a word that stands there already.
    private static func corrects(_ sentence: String, _ before: String) -> Bool {
        var rest = ". \(sentence)"[...], count = 0
        while let start = rest.prefixMatch(of: marker) { (rest, count) = (". " + rest[start.range.upperBound...].drop { !$0.isLetter && !$0.isNumber }, count + 1) }
        // After "at ten, no?" comes what they meant too, and after "I can't, sorry." comes something else.
        let isAnnounced = before.matches(of: marker).last.map { words(before[$0.range.upperBound...]).isEmpty && !["sorry", "actually"].contains(words($0.output).last) } == true
        let said = words(rest), old = words(before)
        guard count > 0 || isAnnounced, let first = said.first, first != "not" else { return false }
        // Nearly every sentence has an "I" or an "it", so there the next word has to stand there as well.
        let isAgain = old.indices.contains { old[$0] == first && (!pronouns.contains(first) || $0 + 1 < old.count && said.count > 1 && old[$0 + 1] == said[1]) }
        return count > 1 || said.count <= 2 || isAgain
    }

    private static let pronouns: Set = ["i", "we", "you", "they", "he", "she", "it", "that", "this", "there"]

    /// Whether a model has only carried out the correction: in their own words, with what they said last, and in the same order,
    /// because "blue instead of green" is something else than "green instead of blue".
    static func isFaithful(_ new: String, to said: String) -> Bool {
        guard new != said, let last = said.matches(of: marker).last else { return new == said }
        let wrong = words(said[..<last.range.lowerBound]), right = words(said[last.range.upperBound...]), new = words(new)
        // What is new in the correction has to be there: in "no, at four" that is the four.
        let news = right.filter { !between.contains($0) && !CommonWords.small.contains($0) && !wrong.contains($0) }
        guard let meant = news.first ?? right.first(where: { !between.contains($0) }), new.contains(meant), new.count * 3 >= wrong.count + right.count else { return false }
        // It is woven out of what came before the correction and what came after it. Each place is how much of both is used up.
        var places: Set = [[0, 0]]
        for word in new where !["a", "an", "the", "and"].contains(word) {
            places = Set(places.flatMap { place in
                [wrong[place[0]...].firstIndex(of: word).map { [$0 + 1, place[1]] }, right[place[1]...].firstIndex(of: word).map { [place[0], $0 + 1] }].compactMap { $0 }
            })
        }
        return !places.isEmpty
    }
}
