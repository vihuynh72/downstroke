import NaturalLanguage

/// The names that stand on the screen while somebody talks. Others have written them, and maybe to trick somebody. So they never
/// change an everyday word, and never one of the person's own names.
extension SoundAlikes {
    /// People, products, files and parts of programs in the text of a window, what matters most first. Only what stands in no dictionary,
    /// because the rest is heard right. It asks the dictionary often, so keep it away from the main thread.
    public static func names(in text: String) -> [String] { names(in: text, isKnown: Fit.isKnown) }

    static func names(in text: String, isKnown: (String) -> Bool) -> [String] {
        // One for all lines, because each new one loads its model again.
        let language = NLLanguageRecognizer()
        var counts: [String: Int] = [:], names: [String] = [], openers: Set<String> = [], others: Set<String> = []
        func take(_ word: String) {
            counts[word, default: 0] += 1
            let digits = word.filter(\.isNumber).count, lower = word.lowercased()
            // "a4ce832" is the number of a commit.
            guard counts[word] == 1, word.count <= 40, word.filter(\.isLetter).count > max(2, digits), digits == 0 || !word.allSatisfy(\.isHexDigit),
                  // Latin letters, "Łukasz" too.
                  letters(word).unicodeScalars.allSatisfy({ $0.value < 0x250 }), !everyday.contains(lower), !isKnown(lower) else { return }
            names.append(word)
        }
        // What the person has written themselves can have the same mistake in it.
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("Me: ") {
            for part in line.split(separator: ":") where isEnglish(part, language) {
                let words = part.split { !$0.isLetter && !$0.isNumber && !"-_.'’".contains($0) }.map(String.init)
                for (i, word) in words.enumerated() {
                    let word = bare([word]).text, parts = word.split { "-_.".contains($0) }.map(String.init)
                    // Nobody says "last.frame.maxY".
                    if parts.count <= 3 { take(word) }
                    if parts.count > 1 { parts.forEach(take) }
                    let isOpener = (i == 0 || words[i - 1].hasSuffix(".")) && i + 1 < words.count && words[i + 1].first!.isLowercase
                    if isOpener { openers.insert(word) } else { others.insert(word) }
                }
            }
        }
        // "Helicase opens the strands" has its capital letter perhaps only from the sentence, so "helicase" is right as well.
        names += openers.subtracting(others).filter { names.contains($0) && !$0.dropFirst().contains(where: \.isUppercase) }.map { $0.lowercased() }.filter { !names.contains($0) }.sorted()
        // For somebody who said neither, "Quillon" is better than the "quillon" of a link.
        func isLarge(_ name: String) -> Bool { name.contains(where: \.isUppercase) && name.contains(where: \.isLowercase) && name.allSatisfy(\.isLetter) }
        let places = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, (isLarge($0.element) ? 0 : 1, -counts[$0.element, default: 0], $0.offset)) })
        return names.sorted { places[$0]! < places[$1]! }
    }

    /// Days, months and languages have a capital letter and are no names.
    private static let everyday: Set<String> = {
        let english = Locale(identifier: "en_US"), languages = Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { $0.count == 2 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = english
        return Set((calendar.weekdaySymbols + calendar.monthSymbols + languages.compactMap { english.localizedString(forLanguageCode: $0) }).map { $0.lowercased() })
    }()

    /// In a sentence of another language nearly every word would be a name.
    private static func isEnglish(_ text: Substring, _ language: NLLanguageRecognizer) -> Bool {
        let words = text.split(separator: " ")
        // A name or a title is no sentence.
        guard words.count > 1, words.contains(where: { $0.first!.isLowercase }) else { return true }
        language.reset()
        language.processString(String(text))
        return language.languageHypotheses(withMaximum: 2).allSatisfy { $0 == .english || $1 < 0.9 }
    }

    /// The name on the screen that these words are meant to be.
    func nameOnScreen(at place: Range<Int>, of words: [String]) -> String? {
        guard Self.isInOne(words[place]), let (name, difference) = nearest(to: words[place]) else { return nil }
        // "Ask Abdul Razak" has one word that is not his.
        for part in [place.dropFirst(), place.dropLast()] where place.count > 1 {
            if let other = nearest(to: words[part.startIndex..<part.endIndex]), other.difference <= difference { return nil }
        }
        let (start, heard, end) = Self.bare(words[place])
        // The dictionary is slow, so it is asked only now.
        if Self.pieces(of: heard).contains(where: { !isKnown($0) && !isKnown($0.lowercased()) }) { return start + name.name + end }
        // "Sarah" is no everyday word either, and perhaps this one is Sara. But Antonia is not Antonio, and Felipe is not Phillip.
        func ends(_ sounds: [Character]) -> [Character?] { [sounds.first, sounds.first(where: "aeiou".contains), sounds.last] }
        guard place.count == 1, difference < 0.12, ends(name.sounds) == ends(Self.sounds(of: heard)), heard.first!.isUppercase, name.name.first!.isUppercase,
              !isKnown(heard.lowercased()), Grammar(place, of: words)?.isAPerson == true else { return nil }
        return start + name.name + end
    }

    /// The name that sounds most like some words, and how much of it sounds different.
    private func nearest(to words: ArraySlice<String>) -> (name: Name, difference: Double)? {
        let heard = Self.bare(words).text, letters = Self.letters(heard), pieces = Self.pieces(of: heard)
        if letters.count >= 3, let name = onScreen.first(where: { $0.letters == letters }) {
            // "Paul" is right also where somebody is called "paul-manole".
            return name.name == name.name.lowercased() && !name.name.contains(".") && heard != heard.lowercased() ? nil : (name, 0)
        }
        // Nobody hears a small word into a name. And a file that only sounds alike is perhaps another file.
        guard letters.count >= 4, !heard.contains("."), pieces.count == 1 || !pieces.contains(where: { CommonWords.small.contains($0.lowercased()) }) else { return nil }
        let sounds = Self.sounds(of: heard).map(Self.code), digits = letters.filter(\.isNumber)
        let found = onScreen.compactMap { name -> (name: Name, difference: Double)? in
            guard name.letters.count >= 4, !name.name.contains("."), abs(name.codes.count - sounds.count) * 2 <= max(name.codes.count, sounds.count) else { return nil }
            let difference = Self.difference(name.codes, sounds)
            guard difference < 0.25, name.letters.filter(\.isNumber) == digits else { return nil }
            // "Worktrees" are more than one worktree.
            let (short, long) = name.letters.count < letters.count ? (name.letters, letters) : (letters, name.letters)
            return long.hasPrefix(short) && ["s", "es", "d", "ed", "ing", "er"].contains(long.dropFirst(short.count)) ? nil : (name, difference)
        }
        return found.min { $0.difference < $1.difference }
    }

    /// "Warm-up" and "and/or" are two words each, and "text.swift" is one.
    private static func pieces(of text: String) -> [String] { text.split { " -/".contains($0) }.map { $0.filter { $0.isLetter || $0 == "'" } }.filter { !$0.isEmpty } }

    /// A number for a sound. Those that are often taken for each other have the same one when it is divided by 8.
    static func code(_ sound: Character) -> Int {
        for (i, alike) in ["aeiou", "kg", "fv", "td", "pb", "$j"].enumerated() {
            if let j = alike.firstIndex(of: sound) { return i * 8 + alike.distance(from: alike.startIndex, to: j) }
        }
        return 80 + 8 * Int(sound.unicodeScalars.first!.value)
    }

    /// How much sounds different, from 0 to 1. A vowel, or a d instead of a t, is only half a mistake.
    private static func difference(_ a: [Int], _ b: [Int]) -> Double {
        func cost(_ sound: Int) -> Int { sound < 8 ? 1 : 2 }
        var row = [0]
        for y in b { row.append(row.last! + cost(y)) }
        for x in a {
            var next = [row[0] + cost(x)]
            for (j, y) in b.enumerated() { next.append(min(row[j + 1] + cost(x), next[j] + cost(y), row[j] + (x == y ? 0 : x / 8 == y / 8 ? 1 : 2))) }
            row = next
        }
        return Double(row.last!) / Double(2 * max(a.count, b.count, 1))
    }
}
