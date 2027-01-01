import NaturalLanguage

/// Carries out the corrections that have a plain pattern, without a model: "five, no, six chairs" and "on the left, sorry, on the right".
enum PlainCorrections {
    /// Nil when it takes more than that to tell what somebody meant.
    static func carriedOut(_ said: String) -> String? {
        var text = said, count = 0
        while let correction = text.firstMatch(of: announced) {
            guard count < 4, let new = replaced(String(text[..<correction.range.lowerBound]), correction.output.1, by: String(text[correction.range.upperBound...]),
                                                sign: correction.output.2.lowercased()) else { return nil }
            (text, count) = (new, count + 1)
        }
        return count > 0 ? text : nil
    }

    /// The sign before it, and the words that announce it: ", wait, no, " or ". Sorry, ".
    private static let announced = #/(?i)([,.;:?!])\s+((?:oh,?\s+)?(?:no|wait|sorry|actually|rather|correction|i meant?|or rather)\b(?:[,.]?\s+(?:no|wait|sorry|actually|rather|i meant?|make that|make it)\b)*(?:,|\.)?)\s+/#

    /// What came before, with the words behind the correction in the place of those that they are meant for.
    private static func replaced(_ before: String, _ mark: Substring, by behind: String, sign: String) -> String? {
        let end = behind.firstIndex { ",.;:?!".contains($0) && $0 != ":" } ?? behind.endIndex
        let old = before.split(separator: " ").map(String.init), new = behind[..<end].split(separator: " ").map(String.init), tail = behind[end...]
        guard let first = new.first, let last = old.last else { return nil }
        let kinds = Grammar.tags(of: before).map(\.tag), newKinds = Grammar.tags(of: new.joined(separator: " ")).map(\.tag)
        func plain(_ word: String) -> String { let word = word.lowercased().filter { $0.isLetter || $0.isNumber || "':".contains($0) }; return word == "an" ? "a" : word }
        func isSame(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }
        // "She knows it, I mean she wrote it" can also explain what came before.
        let isSaidOtherwise = sign.contains("no") || sign.contains("rather"), hasAVerb = newKinds.contains(.verb)
        var start: Int?, rest = 0
        if let kind = sort(of: first), let place = old.lastIndex(where: { sort(of: $0) == kind }) {
            // "Ten minutes late, no, fifteen" changes only the number.
            let others = old[(place + 1)...]
            if zip(new.dropFirst(), others).allSatisfy(isSame), others.count >= new.count - 1 { (start, rest) = (place, others.count - new.count + 1) } else if others.count < new.count { start = place }
        } else if let place = old.indices.last(where: { isSame(old[$0], first) && $0 + new.count <= old.count && isSame(old[$0 + new.count - 1], new.last!) }), new.count > 1, !hasAVerb || isSaidOtherwise {
            // "The first left at the lights, no, the second left".
            (start, rest) = (place, old.count - place - new.count)
        } else if let place = old.lastIndex(where: { isSame($0, first) }), new.count > 1, !hasAVerb || place == 0 && (isSaidOtherwise || isSame(old[1 % old.count], new[1])) {
            start = place
        } else if new.count > 1, isSame(new.last!, last), old.count >= new.count, !hasAVerb {
            // "A red border, no, blue border".
            start = old.count - new.count
        } else if sign != "no", !hasAVerb, let a = kinds.last, let b = newKinds.first, a == b, [.noun, .adjective, .adverb, .personalName, .placeName, .organizationName].contains(a) {
            start = old.count - 1
        }
        guard let start else { return nil }
        let words = old[..<start] + new + old[(old.count - rest)...]
        let text = words.joined(separator: " ")
        // A question stays one.
        return text.prefix(1).uppercased() + text.dropFirst() + (mark == "?" && tail.hasPrefix(".") ? "?" + tail.dropFirst() : tail)
    }

    private enum Sort { case number, day, month }

    /// Of these one takes the place of another.
    private static func sort(of word: String) -> Sort? {
        let word = word.lowercased().filter { $0.isLetter || $0.isNumber }
        if word.contains(where: \.isNumber) || numbers.contains(word) { return .number }
        return days.contains(word) ? .day : months.contains(word) ? .month : nil
    }

    private static let numbers: Set = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
                                       "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred"]
    private static let days: Set = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "yesterday"]
    private static let months: Set = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
}
