/// The last text that was written somewhere, and how to find it there again.
struct LastText {
    let text: String, spot: Spot
    /// All that stood in the field on both sides of it. Nil where the field does not say.
    let around: (before: String, after: String)?
    /// Whether a program in a terminal shows only a few words instead of it.
    var isHidden = false
    let time = ContinuousClock.now

    /// Where it stands in what the field holds now, in UTF-16 units. Also when somebody has corrected something in it, but only without any doubt.
    func stretch(in now: String) -> Range<Int>? {
        let letters = Self.letters(of: now), here = letters.map(\.letter), mine = Self.letters(of: text).map(\.letter)
        let before = around.map { Self.letters(of: $0.before).map(\.letter) }, after = around.map { Self.letters(of: $0.after).map(\.letter) }
        func places(in letters: [Character]?) -> [Int] { letters.map { letters in letters.indices.filter { letters[$0...].starts(with: mine) } } ?? [] }
        let all = places(in: here), isOnlyOne = all.count == 1 && places(in: before).isEmpty && places(in: after).isEmpty
        var found: Range<Int>?
        // When the same words stand there several times, or did before, only its own place tells which are meant.
        if let start = isOnlyOne ? all[0] : all.first(where: { $0 == before?.count }) {
            found = start..<start + mine.count
        } else if all.isEmpty, let before, let after, here.count > before.count + after.count, here.starts(with: before), here.reversed().starts(with: after.reversed()) {
            // Everything around it is as it was, so this is what has become of it.
            let stretch = before.count..<here.count - after.count
            if Self.isVersion(here[stretch], of: mine[...]) { found = stretch }
        }
        return found.flatMap { $0.isEmpty ? nil : letters[$0.lowerBound].place.lowerBound..<letters[$0.upperBound - 1].place.upperBound }
    }

    /// Two thirds of the words have to be left. What was added can be a text of its own, so that may be three words at most.
    private static func isVersion(_ new: ArraySlice<Character>, of old: ArraySlice<Character>) -> Bool {
        func words(_ letters: ArraySlice<Character>) -> [String] { String(letters).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let old = words(old), change = words(new).difference(from: old)
        return change.removals.count * 3 <= old.count && change.insertions.count <= change.removals.count + 3
    }

    /// The letters that count, each with its place. Web pages double the breaks between paragraphs or leave them out, make other spaces of
    /// some, and have signs that nobody sees.
    private static func letters(of text: String) -> [(letter: Character, place: Range<Int>)] {
        var start = 0
        return text.compactMap { letter in
            let place = start..<start + letter.utf16.count
            start = place.upperBound
            return letter.isNewline || "\u{FEFF}\u{200B}".contains(letter) ? nil : (letter.isWhitespace ? " " : letter, place)
        }
    }
}
