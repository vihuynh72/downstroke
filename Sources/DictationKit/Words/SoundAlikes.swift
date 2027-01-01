import Foundation
import NaturalLanguage

/// Finds the person's own names in what a recognizer has written. It hears them right and spells them as it likes, so they are
/// compared by their sound: "Cogni" is Cognee, and "Peradiv" is Paradev.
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

    /// The name that these words are meant to be, with whatever stood around them. Only for what is no word at all: an everyday word
    /// and somebody else's name stay, because nobody can tell from the sound alone that they are wrong.
    private func name(at place: Range<Int>, of words: [String]) -> String? {
        // A name does not go on behind a comma, only behind an initial such as "V."
        guard words[place].dropLast().allSatisfy({ $0.last!.isLetter || $0.count == 2 && $0.last == "." }) else { return nil }
        let text = words[place].joined(separator: " ")
        let start = text.prefix { !$0.isLetter && !$0.isNumber }, rest = text.dropFirst(start.count)
        var end = String(rest.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()), heard = String(rest.dropLast(end.count))
        for mark in ["'s", "’s"] where heard.hasSuffix(mark) { (heard, end) = (String(heard.dropLast(2)), mark + end) }
        let letters = Self.letters(heard), sound = Self.sound(of: heard), parts = Self.parts(of: heard)
        guard letters.count >= 2, !names.contains(where: { $0.name == heard }) else { return nil }
        /// 0 when it is spelled like that, 1 for the same sound, 2 for nearly the same. Nil when it is another word.
        func difference(from name: Name) -> Int? {
            if name.letters == letters || name.misheard.contains(letters) { return 0 }
            if name.sound == sound { return sound.count >= 3 ? 1 : nil }
            let most = name.sound.count / 5
            return parts.count == name.words && most > 0 && name.sound.first == sound.first && abs(name.sound.count - sound.count) <= most
                && Self.distance(name.sound, sound) <= most ? 2 : nil
        }
        let found = names.compactMap { name in difference(from: name).map { (name: name, difference: $0) } }
        // The dictionary is slow, so it is asked last.
        guard !found.isEmpty, parts.contains(where: { !isKnown($0) && !isKnown($0.lowercased()) }) else { return nil }
        let isPart = place.lowerBound > 0 && start.isEmpty && isAName(words[place.lowerBound - 1]) || place.upperBound < words.count && end.isEmpty && isAName(words[place.upperBound])
        return isPart ? nil : found.filter { !$0.name.isGuess || Self.parts(of: $0.name.name).contains { !isKnown($0.lowercased()) } }
            .min { $0.difference < $1.difference }.map { start + $0.name.name + end }
    }

    /// Whether it is a name that is not on the list. What stands beside it belongs to it: "Santa Clarra" is not about Clara.
    private func isAName(_ word: String) -> Bool {
        word.allSatisfy(\.isLetter) && word.first!.isUppercase && !isKnown(word.lowercased()) && !names.contains { $0.name == word }
    }

    /// What kind of word macOS takes each of them for.
    static func tags(of text: String) -> [(tag: NLTag?, word: String, range: Range<String.Index>)] {
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = text
        return tagger.tags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: .omitWhitespace)
            .map { ($0.0, text[$0.1].lowercased(), $0.1) }
    }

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
