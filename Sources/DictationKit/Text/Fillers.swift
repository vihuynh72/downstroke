/// Takes out what says nothing: "um" and "uh", and a "like" or "you know" that commas set apart as an aside. When in doubt it stays, and
/// so does every comma that may be needed.
enum Fillers {
    static func removed(from text: String) -> String {
        var words = text.split(separator: " ").map(String.init), i = 0
        while i < words.count {
            var end = i
            while let count = filler(at: end, since: i, in: words) { end += count }
            if end > i { remove(i..<end, from: &words) } else { i += 1 }
        }
        // Somebody who says nothing but "Hmm." means it.
        return words.isEmpty ? text : words.joined(separator: " ")
    }

    /// How many words from here on are a filler. Those from `start` up to here are fillers too, and go with it.
    private static func filler(at i: Int, since start: Int, in words: [String]) -> Int? {
        guard i < words.count else { return nil }
        let begins = start == 0 || isEnd(words[start - 1]), next = i + 1 < words.count ? core(words[i + 1]) : ""
        // "ER" and "UM" are names, "uh huh" is a yes, and "Hmm?" is a question.
        if hesitations.contains(core(words[i])), !words[i].dropFirst().contains(where: \.isUppercase) {
            return ["huh", "oh"].contains(next) || begins && i == start && mark(words[i]).contains("?") ? nil : 1
        }
        guard i == 0 || (i == start && begins) || words[i - 1].hasSuffix(",") else { return nil }
        let before = start > 0 ? core(words[start - 1]) : ""
        for phrase in asides {
            let end = i + phrase.count
            // A comma stands behind an aside and nowhere in it, and something follows.
            guard end < words.count, zip(phrase, words[i..<end]).allSatisfy({ $0 == core($1) }), words[i..<end - 1].allSatisfy({ mark($0).isEmpty }), mark(words[end - 1]) == "," else { continue }
            let next = core(words[end]), then = end + 1 < words.count ? core(words[end + 1]) : ""
            // Said again right behind it: that is for `Stumbles`, which takes both.
            guard before != next else { return nil }
            let means = switch phrase[0] {
            // "Bring snacks, like, chips" gives an example, "like ten dollars" is about ten, "I was, like, no way" tells what was said, and
            // "like I said" and "Like, share" need their "like".
            case "like": !begins && !CommonWords.small.contains(before) && !before.contains("'") || next.contains(where: \.isNumber) || PlainCorrections.numbers.contains(next) || quoted.contains(next) || words[end].first == "\"" || pronouns.contains(next) && tellings.contains(then) || asked.contains(next)
            // "As you know", "if you know, you know" and "You know, right?".
            case "you": begins && isEnd(words[end]) || ["as", "if", "do", "did", "does", "don't"].contains(before) || words[..<start].suffix(2).map(core) == phrase
            // Behind anything else it can announce a correction.
            case "i": !words[..<start].allSatisfy { openers.contains(core($0)) }
            // "It works, sort of, but" and the answer "Kind of, yeah."
            default: begins || ["yes", "no", "yeah"].contains(before) || ["but", "and", "or", "if"].contains(next)
            }
            return means ? nil : phrase.count
        }
        return nil
    }

    /// Takes them out, and puts commas, full stops and capitals right.
    private static func remove(_ range: Range<Int>, from words: inout [String]) {
        let place = range.lowerBound, begins = place == 0 || isEnd(words[place - 1]), end = mark(words[range.upperBound - 1])
        if !begins {
            let hadComma = words[place - 1].hasSuffix(",")
            if hadComma { words[place - 1].removeLast() }
            if end.contains(where: { ".?!…".contains($0) }) {
                words[place - 1] += end
            } else if !(words[place - 1].last?.isLetter == true || words[place - 1].last?.isNumber == true) {
                // "Note:" has its sign already.
            } else if hadComma && end != "," || (hadComma || end == ",") && range.upperBound < words.count && needsComma(before: range.upperBound, at: place, in: words) {
                words[place - 1] += ","
            }
        }
        words.removeSubrange(range)
        if begins, place < words.count, !words[place].contains(where: \.isUppercase) { words[place] = words[place].prefix(1).uppercased() + words[place].dropFirst() }
    }

    /// Whether the comma before a filler is more than a part of it.
    private static func needsComma(before next: Int, at place: Int, in words: [String]) -> Bool {
        let sentence = words[..<place].reversed().prefix { !isEnd($0) }.reversed().map { $0 }
        let first = core(sentence[0]), last = core(sentence[sentence.count - 1])
        let clause = sentence.dropLast().reversed().prefix { !$0.hasSuffix(",") }.count + 1
        let following = core(words[next]), then = next + 1 < words.count ? core(words[next + 1]) : ""
        // "We need a, um, we need" starts over, and "at three, um, no, four" is a correction, which is found by its comma.
        return sentence.map(core).contains(following) || corrections.contains(following) || following == "i" && ["mean", "meant"].contains(then) || ["yes", "no"].contains(last)
            // "Hi Sam," and "If you can, call me."
            || sentence.count <= 3 && greetings.contains(first) || sentence.count > 2 && subordinates.contains(first)
            // "Tomorrow, we" and the "apples," of a list.
            // "I love cats, dogs are fine."
            || !CommonWords.small.contains(last) && !last.contains("'") && !CommonWords.small.contains(following)
            || clause == 1 && last != "i" && !CommonWords.small.contains(last) && !last.contains("'")
    }

    private static func mark(_ word: String) -> String { String(word.reversed().prefix { ",.;:?!…".contains($0) }.reversed()) }
    private static func core(_ word: String) -> String { String(word.dropLast(mark(word).count)).lowercased().replacing("’", with: "'") }
    private static func isEnd(_ word: String) -> Bool { mark(word).contains { ".?!…".contains($0) } }

    private static let hesitations: Set = ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "hmm"]
    private static let asides = [["like"], ["you", "know"], ["i", "mean"], ["kind", "of"], ["sort", "of"]]
    private static let corrections: Set = ["no", "wait", "sorry", "actually", "rather", "correction", "or", "but"]
    private static let openers: Set = ["so", "and", "but", "well", "yeah", "okay", "ok", "oh"]
    private static let quoted: Set = ["no", "yes", "yeah", "what", "wow", "oh", "okay", "ok", "why", "wait", "sure", "hey"]
    private static let asked: Set = ["share", "comment", "follow", "subscribe"]
    private static let pronouns: Set = ["i", "you", "he", "she", "we", "they"]
    private static let tellings: Set = ["said", "say", "told", "mentioned"]
    private static let greetings: Set = ["hi", "hello", "hey", "dear", "thank"]
    private static let subordinates: Set = ["if", "when", "after", "before", "since", "while", "although", "because", "once", "unless", "as"]
}
