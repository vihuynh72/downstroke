import NaturalLanguage

/// Tells from the grammar of a sentence whether an everyday word means itself, or is a name that was heard as this word.
struct Grammar {
    enum Verdict { case word, name, unclear }
    private typealias Token = (tag: NLTag?, word: String, range: Range<String.Index>)

    private let text: String, tags: [Token], here: Int, end: Int
    private let isOne: Bool, isAtTheStart: Bool, plain: String

    /// Nil when macOS cannot find the words again.
    init?(_ place: Range<Int>, of words: [String]) {
        let start = (words[..<place.lowerBound].lastIndex { ".?!".contains($0.last!) } ?? -1) + 1
        let text = words[start..<min(words.count, place.upperBound + 6)].joined(separator: " "), tags = Self.tags(of: text)
        func token(_ i: Int) -> Int? {
            let skipped = words[start..<i].reduce(0) { $0 + $1.count + 1 }
            let first = text.dropFirst(skipped).firstIndex { $0.isLetter || $0.isNumber } ?? text.endIndex
            return tags.firstIndex { $0.range.contains(first) }
        }
        guard let here = token(place.lowerBound), let end = token(place.upperBound - 1) else { return nil }
        (self.text, self.tags, self.here, self.end) = (text, tags, here, end)
        (isOne, isAtTheStart, plain) = (place.count == 1, place.lowerBound == start, words[place].joined(separator: " ").filter { $0.isLetter || $0 == " " })
    }

    private var last: Token? { here > 0 ? tags[here - 1] : nil }
    private var after: Token? { end + 1 < tags.count ? tags[end + 1] : nil }

    /// The words right beside it that are written like names. Together they can be a longer one, such as "Google Cloud" and "Jeff Bezos".
    /// One that is not sure has its capital letter perhaps only because it begins the sentence.
    var namesBeside: [(name: String, isSure: Bool)] {
        guard plain.first?.isUppercase == true else { return [] }
        let before = last.map { ($0, here > 1 || [.organizationName, .placeName].contains($0.tag)) }, behind = after.map { ($0, false) }
        return [before, behind].compactMap { $0 }.map { (String(text[$0.range]), $1) }.filter { name, _ in
            name.first!.isUppercase && name.contains(where: \.isLowercase) && !Self.titles.contains(name)
        }
    }

    var isANoun: Bool { tags[here].tag == .noun }
    var isAPerson: Bool { tags[here].tag == .personalName }

    /// A name needs nothing in front of it, so "the clock", "a better clock" and "Sam's clock" are things. And "ask clock", "clock said"
    /// and "can clock do that?" are about somebody.
    var verdict: Verdict {
        let tag = tags[here].tag, isAThing = hasArticle && after?.tag != .noun
        // "The Cloud" is no name of anybody, but "my Clock account" is about one.
        if SoundAlikes.hasCapital(plain.split(separator: " ").map(String.init), isAtTheStart: isAtTheStart) { return isAThing && isOne ? .word : .unclear }
        // "Go here" and "the right data" are everyday words, and "the clock code" is not.
        if !isOne { return isAThing && tag == .adjective || plain.split(separator: " ").allSatisfy { CommonWords.small.contains($0.lowercased()) } ? .word : .unclear }
        if CommonWords.contains(plain) || tag == .number || isDone || isAThing || hasArticle && tag == .adjective { return .word }
        let isAQuestion = last.map { Self.helpers.contains($0.word) } == true && (here == 1 || Self.askers.contains(tags[here - 2].word))
        let isGiven = last?.word == "to" && tags[..<here].last { $0.tag == .verb }.map { Self.givers.contains($0.word) } == true
        if isAQuestion || isGiven || last.map({ Self.calls.contains($0.word) }) == true { return after?.tag == .noun ? .unclear : .name }
        // "We clock in", "you can link them", "set the table" and "that is funny".
        let isToBegin = here == 0 || last?.word == "to" || last.map { Self.helpers.contains($0.word) } == true && [.pronoun, .noun].contains(tags[here - 2].tag)
        if tag == .verb, isToBegin, after.map({ [.determiner, .pronoun, .particle, .noun, .adverb].contains($0.tag) }) == true { return .word }
        if [.verb, .adjective, .adverb].contains(tag), last.map({ Self.doers.contains($0.word) || tag != .verb && Self.beings.contains($0.word) }) == true { return .word }
        let does = after.map { Self.helpers.contains($0.word) || Self.deeds.contains($0.word) } == true
        if [.noun, .pronoun].contains(tag), ![.noun, .adjective].contains(last?.tag), does { return .name }
        return isLikeItsNeighbour ? .word : .unclear
    }

    /// "Clock in at nine" and "clock out", but not "clock in the terminal".
    private var isDone: Bool {
        let other = end + 2 < tags.count ? tags[end + 2].tag : nil
        return after.map { ["in", "out", "off"].contains($0.word) } == true && !([.determiner, .noun, .pronoun] + Self.names).contains(other)
    }

    /// Whether an article or something like it stands before it, as in "a much better clock" or "Sam's clock".
    private var hasArticle: Bool {
        for (i, last) in tags[..<here].enumerated().reversed() {
            switch last.tag {
            // "He says that clock is slow."
            case .determiner? where last.word == "that" && i > 0 && after?.tag == .verb: return false
            case _ where ["more", "less", "which", "whose"].contains(last.word), .determiner?, .number?: return true
            case .particle?: return last.word.hasSuffix("s")
            // "Open clock" begins with a verb, whatever the tagger thinks.
            case .adjective? where i > 0 && last.word != "sure", .adverb?: continue
            default: return false
            }
        }
        return false
    }

    /// "Cloud storage" and "modern art" belong together, and "clock session" does not. In "every time clock runs" they only stand together.
    private var isLikeItsNeighbour: Bool {
        guard let meaning = NLEmbedding.wordEmbedding(for: .english) else { return false }
        let others = [last.flatMap { CommonWords.small.contains($0.word) ? nil : $0 }, after.flatMap { CommonWords.articles.contains($0.word) ? nil : $0 }]
        return others.contains { other in
            other.map { [.noun, .adjective].contains($0.tag) && meaning.distance(between: tags[here].word, and: $0.word) < 1.2 } == true
        }
    }

    /// What kind of word macOS takes each of them for.
    static func tags(of text: String) -> [(tag: NLTag?, word: String, range: Range<String.Index>)] {
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = text
        // It does not know by itself what language a few words are.
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
        return tagger.tags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: .omitWhitespace)
            .map { ($0.0, text[$0.1].lowercased(), $0.1) }
    }

    private static let names: [NLTag?] = [.personalName, .organizationName, .placeName]
    private static let titles: Set = ["Professor", "Doctor", "Dr", "Mr", "Mrs", "Ms", "Team", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    private static let calls: Set = ["ask", "asks", "asked", "asking", "tell", "tells", "told", "telling", "let", "hey", "hi", "hello", "dear", "thank", "thanks"]
    private static let givers: Set = ["give", "gave", "given", "send", "sent", "say", "said", "talk", "talked", "talking", "speak", "spoke", "switch", "switched",
                                      "move", "moved", "show", "showed", "write", "wrote", "connect", "connected", "compared"]
    private static let helpers: Set = ["is", "was", "did", "does", "do", "can", "could", "will", "would", "should", "has", "have", "had", "may", "might", "must"]
    private static let deeds: Set = ["said", "says", "knows", "thinks", "wants", "asks", "asked", "told", "wrote", "writes", "forgot", "answered"]
    private static let askers: Set = ["what", "why", "how", "when", "where", "who", "and", "or", "but", "so", "then"]
    private static let doers: Set = ["i", "we", "you", "they", "he", "she", "it", "please", "not", "n't"]
    private static let beings: Set = ["is", "was", "are", "were", "be", "'s", "'re", "very", "so", "too", "looks", "feels", "sounds"]
}
