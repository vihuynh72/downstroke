import Foundation

extension SoundAlikes {
    /// What somebody has put right by hand in a text that was written for them.
    public struct Correction: Hashable, Sendable {
        public let name: String
        /// What stood there instead. Nil when that says nothing about the next time.
        public let misheard: String?
    }

    /// The names that somebody has put right in a text by hand: what stands there now instead of something that sounds alike.
    /// Whatever else they have changed says nothing about names, and a text that they wrote anew says nothing at all.
    /// Ask the same names that the text was written with, and only once nobody types any more: half a word is no name.
    public func learned(from typed: String, to now: String) -> [Correction] {
        let old = typed.split(whereSeparator: \.isWhitespace).map(String.init), new = now.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !old.isEmpty, old.count <= 2000, new.count <= 4000 else { return [] }
        let was = old.map(Self.letters), stands = new.map(Self.letters)
        // How many words are the same, in the same order, from each place on.
        let row = new.count + 1
        var same = [UInt16](repeating: 0, count: (old.count + 1) * row)
        for i in old.indices.reversed() {
            for j in new.indices.reversed() {
                same[i * row + j] = was[i] == stands[j] ? same[(i + 1) * row + j + 1] + 1 : max(same[(i + 1) * row + j], same[i * row + j + 1])
            }
        }
        guard old.count <= 3 || Int(same[0]) * 5 >= old.count * 2 else { return [] }
        var found: [Correction] = [], i = 0, j = 0, start = (0, 0)
        func compare() {
            guard (1...3).contains(i - start.0), (1...3).contains(j - start.1), let correction = correction(of: old[start.0..<i], to: start.1..<j, of: new),
                  !found.contains(where: { $0.name == correction.name }) else { return }
            found.append(correction)
        }
        while i < old.count, j < new.count {
            if was[i] == stands[j], same[i * row + j] == same[(i + 1) * row + j + 1] + 1 {
                // What stands before the first word that is the same can be somebody else's text.
                if i > 0 { compare() }
                (i, j) = (i + 1, j + 1)
                start = (i, j)
            } else if same[(i + 1) * row + j] >= same[i * row + j + 1] { i += 1 } else { j += 1 }
        }
        if start != (0, 0) {
            // The last words of the text, and as many of those that stand there now.
            (i, j) = (old.count, min(new.count, start.1 + old.count - start.0))
            compare()
        }
        return Array(found.prefix(5))
    }

    private func correction(of wrong: ArraySlice<String>, to place: Range<Int>, of words: [String]) -> Correction? {
        func bare(_ words: ArraySlice<String>) -> String {
            let text = words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
            return text.hasSuffix("'s") || text.hasSuffix("’s") ? String(text.dropLast(2)) : text
        }
        let heard = bare(wrong), name = bare(words[place]), old = Self.letters(heard), new = Self.letters(name), a = Self.sound(of: heard), b = Self.sound(of: name)
        let parts = Self.parts(of: name), said = Self.parts(of: heard)
        // 2027 instead of 2026 is no name.
        guard name.count(where: \.isLetter) >= 3, old.filter(\.isNumber) == new.filter(\.isNumber), old != new || wrong.count != place.count,
              !parts.contains(where: { CommonWords.small.contains($0.lowercased()) }) else { return nil }
        // Nobody knows the word, or somebody has given it a capital letter, or macOS knows somebody of that name.
        let isAtTheStart = place.lowerBound == 0 || ".?!".contains(words[place.lowerBound - 1].last!)
        let hasCapital = Self.hasCapital(parts, isAtTheStart: isAtTheStart)
        let around = words[max(0, place.lowerBound - 5)..<min(words.count, place.upperBound + 5)].joined(separator: " ")
        let isSomebody = Grammar.tags(of: around).contains { $0.tag == .personalName && $0.word == name.lowercased() }
        guard isSomebody || parts.contains(where: { !isKnown($0.lowercased()) }) || hasCapital && !Self.hasCapital(said, isAtTheStart: isAtTheStart) else { return nil }
        // Tuesday and Thursday sound alike as well. But both are names, so that was a change of mind, and so is Swift and SwiftUI.
        let isAName = names.contains { $0.name == heard } || said.count == 1 && isKnown(heard) && !isKnown(heard.lowercased())
        guard a == b || !isAName && a.first == b.first && Self.distance(a, b) * 3 <= max(a.count, b.count) && !old.hasPrefix(new) && !new.hasPrefix(old) else { return nil }
        // An everyday word that became one in small letters can be a typing mistake, so that has to happen twice.
        let isCertain = isSomebody || hasCapital || said.contains { !isKnown($0.lowercased()) } || names.contains { $0.name == name }
        return Correction(name: name, misheard: isAName || !isCertain || old == new || said.allSatisfy(CommonWords.contains) ? nil : heard)
    }
}
