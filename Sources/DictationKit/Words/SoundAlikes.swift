import Foundation
import NaturalLanguage

/// Finds the person's own names in what a recognizer has written. It hears them right and spells them as it likes, so they are
/// compared by their sound: "Cogni" is Cognee, and "Parade F" is Paradev.
public struct SoundAlikes: Sendable {
    struct Name: Sendable {
        let name: String, letters: String, sound: [Character], words: Int
        /// The letters of what was written instead of it before.
        let misheard: Set<String>
        /// Nobody has put it into the list, so it counts only if it is not an everyday word.
        let isGuess: Bool
    }

    let names: [Name]
    /// Whether a word is one that everybody knows, as it is written.
    let isKnown: @Sendable (String) -> Bool

    /// `onScreen` are the names that stand there right now. `misheard` says how a name was spelled wrong before.
    public init(_ names: [String], onScreen: [String] = [], misheard: [String: [String]] = [:], isKnown: @escaping @Sendable (String) -> Bool) {
        func entry(_ name: String, isGuess: Bool) -> Name {
            let words = name.split(separator: " ").map(String.init), letters = Self.letters(name)
            // If Claude was "clock" once, "clock code" is Claude Code.
            let spellings = words.reduce([""]) { starts, word in
                starts.flatMap { start in ([word] + (misheard[word] ?? [])).map { start + Self.letters($0) } }
            }
            return Name(name: name, letters: letters, sound: Self.sound(of: name), words: words.count,
                        misheard: Set(spellings + (misheard[name] ?? []).map(Self.letters)).subtracting([letters]), isGuess: isGuess)
        }
        // Most people are called by one of their names.
        var seen = Set(onScreen + names)
        let parts = (onScreen + names).flatMap { $0.split(separator: " ").map(String.init) }.filter { seen.insert($0).inserted }
        self.names = onScreen.map { entry($0, isGuess: true) } + names.map { entry($0, isGuess: false) } + parts.map { entry($0, isGuess: true) }
        self.isKnown = isKnown
    }

    public func corrected(_ text: String) -> String {
        guard !names.isEmpty else { return text }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init), i = 0
        while i < words.count {
            // The longest name first, so that "An Nguyen" is found before "An".
            for count in stride(from: min(4, words.count - i), to: 0, by: -1) {
                guard let name = name(at: i..<i + count, of: words) else { continue }
                words.replaceSubrange(i..<i + count, with: [name])
                break
            }
            i += 1
        }
        return words.joined(separator: " ")
    }

    /// The name that these words are meant to be, with whatever stood around them.
    private func name(at place: Range<Int>, of words: [String]) -> String? {
        // A name does not go on behind a comma, only behind an initial such as "V."
        guard words[place].dropLast().allSatisfy({ $0.last!.isLetter || $0.count == 2 && $0.last == "." }) else { return nil }
        let text = words[place].joined(separator: " ")
        let start = text.prefix { !$0.isLetter && !$0.isNumber }, rest = text.dropFirst(start.count)
        var end = String(rest.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()), heard = String(rest.dropLast(end.count))
        for mark in ["'s", "’s"] where heard.hasSuffix(mark) { (heard, end) = (String(heard.dropLast(2)), mark + end) }
        let letters = Self.letters(heard), sound = Self.sound(of: heard)
        guard letters.count >= 2, !names.contains(where: { $0.name == heard }) else { return nil }
        let parts = Self.parts(of: heard), isOne = parts.count == 1
        // The first word of a sentence has a capital letter anyway.
        let hasCapital = Self.hasCapital(parts, isAtTheStart: place.lowerBound == 0 || ".?!".contains(words[place.lowerBound - 1].last!))
        lazy var isUnusual = hasCapital || parts.contains { !isKnown($0.lowercased()) }
        // "I will call you" has nothing to do with somebody called Will.
        guard !isOne || !CommonWords.contains(heard) || isUnusual else { return nil }
        lazy var meansItself = Self.meansItself(place.lowerBound, of: words, hasCapital: hasCapital)
        /// 0 when it is spelled like that, 1 for the same sound, 2 for nearly the same. Nil when it is another word.
        func difference(from name: Name) -> Int? {
            if name.letters == letters {
                // "In notion" is meant to be Notion, and "a notion" is not.
                let isAThing = isOne ? meansItself : place.lowerBound > 0 && CommonWords.articles.contains(words[place.lowerBound - 1].lowercased())
                return isUnusual || !isAThing ? 0 : nil
            }
            if name.misheard.contains(letters) {
                let isAThing = isOne ? parts.allSatisfy { isKnown($0.lowercased()) } && meansItself : !isUnusual && parts.contains { CommonWords.small.contains($0.lowercased()) }
                return isAThing ? nil : 0
            }
            if name.sound == sound { return sound.count >= 3 && isUnusual ? 1 : nil }
            let most = name.sound.count / 5
            return parts.count == name.words && most > 0 && name.sound.first == sound.first && abs(name.sound.count - sound.count) <= most
                && Self.distance(name.sound, sound) <= most && parts.contains { !isKnown($0) } ? 2 : nil
        }
        let found = names.compactMap { name in difference(from: name).map { (name: name, difference: $0) } }
            .filter { !$0.name.isGuess || Self.parts(of: $0.name.name).contains { !isKnown($0.lowercased()) } }
        return found.min { $0.difference < $1.difference }.map { start + $0.name.name + end }
    }

    /// Whether an everyday word means what it always means, and is no name that was heard as this word. A name needs nothing in front
    /// of it: "the clock", "old clock" and "Sam's clock" are things, and in "clock in at nine" it is not even a noun.
    private static func meansItself(_ i: Int, of words: [String], hasCapital: Bool) -> Bool {
        let start = (words[..<i].lastIndex { ".?!".contains($0.last!) } ?? -1) + 1
        let before = words[start..<i].map { $0 + " " }.joined(), text = before + words[i...].prefix(6).joined(separator: " ")
        let tags = tags(of: text), place = text.dropFirst(before.count).firstIndex { $0.isLetter || $0.isNumber } ?? text.endIndex
        guard let here = tags.firstIndex(where: { $0.range.contains(place) }) else { return true }
        let last = here > 0 ? tags[here - 1] : nil, tag = tags[here].tag, next = tags.dropFirst(here + 1)
        // Written like a name, it is one. In "Google Cloud" it belongs to another.
        if hasCapital { return [.personalName, .organizationName, .placeName].contains(last?.tag) }
        // "Clock in at nine" and "clock out", but not "clock in the terminal".
        let isDone = next.first.map { ["in", "out", "off"].contains($0.word) } == true
            && ![.determiner, .noun, .pronoun, .personalName, .organizationName, .placeName].contains(next.dropFirst().first?.tag)
        if tag == .number || isDone { return true }
        // "Ask clock", "can clock do that?" and "I gave it to clock" are about somebody, and "ask funny questions" is not.
        let isAQuestion = last.map { helpers.contains($0.word) } == true && (here == 1 || askers.contains(tags[here - 2].word))
        let isGiven = last?.word == "to" && tags[..<here].last { $0.tag == .verb }.map { givers.contains($0.word) } == true
        if next.first?.tag != .noun, isAQuestion || isGiven || last?.tag == .preposition || last.map({ calls.contains($0.word) }) == true { return false }
        if [.verb, .adjective, .adverb, .preposition, .determiner, .particle, .conjunction].contains(tag) { return true }
        // "Cloud storage" and "modern art" belong together, and "clock session" does not.
        let meaning = NLEmbedding.wordEmbedding(for: .english)
        for case let other? in [last, next.first] where [.noun, .adjective].contains(other.tag) {
            if let meaning, meaning.distance(between: tags[here].word, and: other.word) < 1.2 { return true }
        }
        // "A better tool": all that stands before it up to "a" belongs to it.
        for (i, last) in tags[..<here].enumerated().reversed() {
            switch last.tag {
            case _ where ["more", "less", "which", "whose"].contains(last.word), .determiner?, .number?: return true
            case .particle?: return last.word.hasSuffix("s")
            case .adverb?: continue
            // "Use clock" and "open clock" begin with a verb, whatever the tagger thinks.
            case .noun?, .adjective?: return i > 0 && last.word != "sure"
            default: return false
            }
        }
        return false
    }

    /// What kind of word macOS takes each of them for.
    static func tags(of text: String) -> [(tag: NLTag?, word: String, range: Range<String.Index>)] {
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = text
        return tagger.tags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: .omitWhitespace)
            .map { ($0.0, text[$0.1].lowercased(), $0.1) }
    }

    private static let calls: Set = ["ask", "asks", "asked", "asking", "tell", "tells", "told", "telling", "let", "hey", "hi", "hello", "dear", "thank", "thanks"]
    private static let givers: Set = ["give", "gave", "given", "send", "sent", "say", "said", "talk", "talked", "talking", "speak", "spoke", "switch", "switched",
                                      "move", "moved", "show", "showed", "write", "wrote", "connect", "connected", "compared"]
    private static let helpers: Set = ["is", "was", "did", "does", "do", "can", "could", "will", "would", "should", "has", "have", "had", "may", "might", "must"]
    private static let askers: Set = ["what", "why", "how", "when", "where", "who", "and", "or", "but", "so", "then"]

    static func parts(of text: String) -> [String] {
        text.split(separator: " ").map { $0.filter { $0.isLetter || $0 == "'" } }.filter { !$0.isEmpty }
    }

    /// Whether it is written like a name. At the start of a sentence one capital letter says nothing, but those in "GitHub" do.
    static func hasCapital(_ parts: [String], isAtTheStart: Bool) -> Bool {
        parts.enumerated().contains { i, part in
            part != "I" && !part.hasPrefix("I'") && (i > 0 || !isAtTheStart ? part[...] : part.dropFirst()).contains(where: \.isUppercase)
        }
    }

    static func letters(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacing("đ", with: "d").filter { $0.isLetter || $0.isNumber }
    }

    /// One sign for each sound that people and recognizers can tell apart: all vowels are one, and so are d and t.
    static func sound(of text: String) -> [Character] {
        var letters = letters(text)
        for (written, spoken) in [("tch", "$"), ("sch", "$"), ("sh", "$"), ("ch", "$"), ("ph", "f"), ("gh", ""), ("ck", "k"), ("qu", "kw"), ("th", "t"),
                                  ("wh", "w"), ("x", "ks"), ("ce", "se"), ("ci", "si"), ("cy", "sy")] where letters.contains(written) {
            letters = letters.replacing(written, with: spoken)
        }
        let same: [Character: Character] = ["c": "k", "q": "k", "g": "k", "z": "s", "v": "f", "d": "t", "b": "p", "j": "$",
                                            "e": "a", "i": "a", "o": "a", "u": "a", "y": "a"]
        var sound: [Character] = []
        for (i, letter) in letters.enumerated() {
            let next = letters.dropFirst(i + 1).first
            // Nobody hears an h without a vowel behind it, or an e at the end.
            if letter == "h", !(next.map("aeiouy".contains) ?? false) { continue }
            if letter == "e", next == nil, sound.last != "a", sound.contains("a") { continue }
            let sign = same[letter] ?? letter
            if sign != sound.last { sound.append(sign) }
        }
        return sound
    }

    /// How many sounds have to be changed, added or taken away.
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var next = [i + 1]
            for (j, y) in b.enumerated() { next.append(min(row[j + 1] + 1, next[j] + 1, row[j] + (x == y ? 0 : 1))) }
            row = next
        }
        return row[b.count]
    }
}
