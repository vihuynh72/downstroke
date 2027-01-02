import Foundation

/// Finds the person's own names in what a recognizer has written. It hears them right and spells them as it likes, so they are
/// compared by their sound: "Cogni" is Cognee, and "Peradiv" is Paradev.
public struct SoundAlikes: Sendable {
    struct Name: Sendable {
        let name: String, letters: String, sound: [Character], sounds: [Character], codes: [Int], words: Int
        /// The letters of what was written instead of it before.
        let misheard: Set<String>
        /// Nobody has put it into the list, so it counts only if it is not an everyday word.
        let isGuess: Bool
    }

    let names: [Name], onScreen: [Name]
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
            // An abbreviation is said letter by letter, so its sound says nothing: "ask" is not ASGC.
            let isSpelledOut = !name.contains(where: \.isLowercase)
            let sounds = isSpelledOut ? [] : Self.sounds(of: name)
            return Name(name: name, letters: letters, sound: Self.sound(of: sounds), sounds: sounds, codes: sounds.map(Self.code), words: words.count,
                        misheard: Set(spellings + (misheard[name] ?? []).map(Self.letters)).subtracting([letters]), isGuess: isGuess)
        }
        // Most people are called by one of their names.
        var seen = Set(names)
        let parts = names.flatMap { $0.split(separator: " ").map(String.init) }.filter { seen.insert($0).inserted }
        self.names = names.map { entry($0, isGuess: false) } + parts.map { entry($0, isGuess: true) }
        self.onScreen = onScreen.map { entry($0, isGuess: true) }
        self.isKnown = isKnown
    }

    public func corrected(_ text: String) -> String {
        // The person's own names go first, so nothing on a screen can change what becomes of them.
        let own = names.isEmpty ? text : replaced(text, isRight: isListed, by: name)
        return onScreen.isEmpty ? own : replaced(own, isRight: { text in isListed(text) || onScreen.contains { $0.name == text } }, by: nameOnScreen)
    }

    private func replaced(_ text: String, isRight: (String) -> Bool, by name: (Range<Int>, [String]) -> String?) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init), i = 0
        while i < words.count {
            // The longest name first, so that "An Nguyen" is found before "An".
            for count in stride(from: min(4, words.count - i), to: 0, by: -1) {
                if isRight(Self.bare(words[i..<i + count]).text) { i += count - 1; break }
                guard let name = name(i..<i + count, words) else { continue }
                words.replaceSubrange(i..<i + count, with: [name])
                break
            }
            i += 1
        }
        return words.joined(separator: " ")
    }

    private func isListed(_ name: String) -> Bool { names.contains { $0.name == name } }

    /// How well some words fit a name. Spelled like it, or as it was misheard before, is better than the same sound.
    private enum Fitness: Int { case spelled, misheard, sameSound, nearly, distant }

    /// The name that these words are meant to be, with whatever stood around them.
    private func name(at place: Range<Int>, of words: [String]) -> String? {
        guard Self.isInOne(words[place]) else { return nil }
        let (start, heard, end) = Self.bare(words[place]), letters = Self.letters(heard), sound = Self.sound(of: heard), parts = Self.parts(of: heard)
        guard letters.count >= 2 else { return nil }
        func fitness(of name: Name) -> Fitness? {
            if name.letters == letters { return .spelled }
            if name.misheard.contains(letters) { return .misheard }
            // "Zwift too" sounds like SwiftUI, but nobody hears a small word into a name.
            guard parts.count == 1 || !parts.contains(where: { CommonWords.small.contains($0.lowercased()) }) else { return nil }
            if name.sound == sound { return sound.count >= 3 ? .sameSound : nil }
            let most = name.sound.count / 5
            guard parts.count == name.words, name.sound.count >= 4, name.sound.first == sound.first, abs(name.sound.count - sound.count) <= max(1, most) else { return nil }
            let distance = Self.distance(name.sound, sound)
            return distance <= most ? .nearly : distance == 1 ? .distant : nil
        }
        let found = names.compactMap { name in fitness(of: name).map { (name: name, fitness: $0) } }
        // The dictionary is slow, so it is asked only now.
        guard !found.isEmpty, let best = found.filter({ !$0.name.isGuess || Self.parts(of: $0.name.name).contains { !isKnown($0.lowercased()) } })
            .min(by: { $0.fitness.rawValue < $1.fitness.rawValue }), isMeant(best.fitness, by: parts, at: place, of: words) else { return nil }
        return start + best.name.name + end
    }

    /// A name does not go on behind a comma, only behind an initial such as "V."
    static func isInOne(_ words: ArraySlice<String>) -> Bool { words.dropLast().allSatisfy { $0.last!.isLetter || $0.last!.isNumber || $0.count == 2 && $0.last == "." } }

    /// The words without what stands around them: brackets, a comma, or the end of "Claude's".
    static func bare(_ words: ArraySlice<String>) -> (start: String, text: String, end: String) {
        let text = words.joined(separator: " "), start = text.prefix { !$0.isLetter && !$0.isNumber }, rest = text.dropFirst(start.count)
        let end = String(rest.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()), bare = rest.dropLast(end.count)
        let mark = ["'s", "’s"].first(where: bare.hasSuffix) ?? ""
        return (String(start), String(bare.dropLast(mark.count)), mark + end)
    }

    /// Whether a text begins with one of the names. Then it needs its capital letter in the middle of a sentence too.
    public func stand(atTheStartOf text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).prefix(4).map(String.init)
        return words.indices.contains { i in names.contains { !$0.isGuess && $0.name == Self.bare(words[...i]).text } }
    }

    private func isMeant(_ fitness: Fitness, by heard: [String], at place: Range<Int>, of words: [String]) -> Bool {
        let isNoWord = heard.contains { !isKnown($0) && !isKnown($0.lowercased()) } || words[place].contains { $0.contains(where: \.isLetter) && $0.contains(where: \.isNumber) }
        guard let grammar = Grammar(place, of: words) else { return false }
        // "Google Cloud" is not about Claude.
        if grammar.namesBeside.contains(where: { !isListed($0.name) && ($0.isSure || !isKnown($0.name.lowercased())) }) { return false }
        // What is no word at all can only be the name.
        if isNoWord { return fitness != .distant }
        switch fitness {
        // The person's own list says so, so only a clear everyday word is one.
        case .misheard: return grammar.verdict != .word || heard.contains { !isKnown($0.lowercased()) }
        // "Resend it" and "a swift answer" are everyday words, and names as well.
        case .spelled: return grammar.verdict == .name || grammar.verdict == .unclear && grammar.isANoun
        // That it sounds like a name says little, so there has to be one. "Ask users" needs none, and "Ask Quinn" has one.
        default: return grammar.verdict == .name && heard.allSatisfy { $0 == $0.lowercased() && !$0.hasSuffix("s") }
        }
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
        // Folding takes long, and plain letters do not need it.
        let small = text.utf8.allSatisfy { $0 < 128 } ? text.lowercased()
            : text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacing("đ", with: "d")
        return small.filter { $0.isLetter || $0.isNumber }
    }

    /// One sign for each sound that people and recognizers can tell apart: all vowels are one, and so are d and t.
    static func sound(of text: String) -> [Character] { sound(of: sounds(of: text)) }

    static func sound(of sounds: [Character]) -> [Character] {
        let same: [Character: Character] = ["g": "k", "v": "f", "d": "t", "b": "p", "j": "$", "e": "a", "i": "a", "o": "a", "u": "a"]
        return sounds.reduce(into: []) { sound, letter in
            let sign = same[letter] ?? letter
            if sign != sound.last { sound.append(sign) }
        }
    }

    /// One sign for each sound, however it is spelled: "Clavio" and "Klaviyo" are the same.
    static func sounds(of text: String) -> [Character] {
        var letters = letters(text)
        // "Xiomara" and "Xavier" begin like "see", and "Xcode" does not.
        if letters.first == "x", letters.dropFirst().first.map("aeiouy".contains) == true { letters = "s" + letters.dropFirst() }
        // "Raghu" and "Meghan" have a g, and "high" has none.
        if letters.contains("gh") { letters = letters.replacing(#/gh(?=[aeiouy])/#, with: "g") }
        for (written, spoken) in [("chr", "kr"), ("tch", "$"), ("sch", "$"), ("sh", "$"), ("ch", "$"), ("ph", "f"), ("gh", ""), ("ck", "k"), ("qu", "kw"), ("th", "t"),
                                  ("wh", "w"), ("x", "ks"), ("ce", "se"), ("ci", "si"), ("cy", "sy")] where letters.contains(written) {
            letters = letters.replacing(written, with: spoken)
        }
        let same: [Character: Character] = ["c": "k", "q": "k", "z": "s", "y": "i"]
        var sounds: [Character] = []
        for (i, letter) in letters.enumerated() {
            let next = letters.dropFirst(i + 1).first
            // Nobody hears an h without a vowel behind it, or an e at the end.
            if letter == "h", !(next.map("aeiouy".contains) ?? false) { continue }
            if letter == "e", next == nil, let last = sounds.last, !"aeiou".contains(last), sounds.contains(where: "aeiou".contains) { continue }
            let sign = same[letter] ?? letter
            if sign != sounds.last { sounds.append(sign) }
        }
        return sounds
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
