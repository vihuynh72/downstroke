#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import NaturalLanguage

/// Makes a text look as if it had been typed where the cursor is.
public enum Fit {
    /// `before` and `after` stand around the cursor, and are nil where the app does not say. Only what they call for is changed: a
    /// space, a small letter in the middle of a sentence, and no full stop when the line goes on. In a field of one line, such as a
    /// search or a title, one sentence has none either.
    /// `isKnown` says whether a word is an everyday one as it is written. Whoever has a list of names says no to them, because
    /// "notion" and "slack" are words as well.
    /// `last` is a message from here that was left without its full stop, as people do. When it goes on after all, it gets one.
    public static func fitted(
        _ text: String, before: String?, after: String?, isOneLine: Bool = false, last: String? = nil, isKnown: (String) -> Bool = Fit.isKnown
    ) -> String {
        guard let first = text.first, !first.isWhitespace else { return text }
        if let before, let last, let end = last.last, end.isLetter || end.isNumber, before.hasSuffix(last) {
            return "." + fitted(text, before: before + ".", after: after, isKnown: isKnown)
        }
        let line = (before ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last!, goesOn = isInASentence(line)
        var text = goesOn ? startingSmall(text, behind: line, isKnown) : text
        if let last = line.last, !last.isWhitespace, !opens(line), !closing.contains(first) { text = " " + text }
        let rest = (after ?? "").prefix { !$0.isNewline }, next = rest.first { !$0.isWhitespace }
        // It stays between two sentences.
        let isInTheWay = next.map { goesOn || !$0.isUppercase } ?? (isOneLine && !(line + text).contains(#/[.!?…]["'”’)]*\s/#))
        if isInTheWay, text.hasSuffix("."), !text.hasSuffix("..") { text.removeLast() }
        if let next, next == rest.first, !closing.contains(next), !"\"'-–—/".contains(next) { text += " " }
        return text
    }

    /// These stand right behind a word.
    private static let closing = ",.;:!?)]}”’…%"

    /// Whether the dictionary of the system has a word as it is written. "Colour" is one as well.
#if canImport(AppKit)
    public static func isKnown(_ word: String) -> Bool {
        languages.contains { NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: $0, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    }

    /// In a language that is not there every word would be right.
    private static let languages = ["en"] + NSSpellChecker.shared.availableLanguages.filter { $0 == "en_GB" }
#else
    public static func isKnown(_ word: String) -> Bool {
        ["en_US", "en_GB"].contains { UITextChecker().rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: word.utf16.count), startingAt: 0, wrap: false, language: $0).location == NSNotFound }
    }
#endif

    /// Whether the next word belongs right behind this, as after a bracket or "@".
    private static func opens(_ line: Substring) -> Bool {
        let before = line.dropLast().last
        switch line.last {
        // The same sign also closes a quotation.
        case "\"", "'": return before.map { $0.isWhitespace || "([{".contains($0) } ?? true
        // "well-known", and "this - that".
        case "-": return before?.isWhitespace == false
        case let last?: return "([{“‘«„/\\@#$€£_~".contains(last)
        case nil: return true
        }
    }

    /// Whether what comes behind this line goes on with a sentence. After a colon or a smiley it can be both.
    private static func isInASentence(_ line: Substring) -> Bool {
        // The beginning of an entry in a list.
        guard line.wholeMatch(of: #/\s*([-–—]|\d+\))\s*/#) == nil else { return false }
        var rest = line
        while let last = rest.last {
            if last.isLetter || last.isNumber || ",;-–—".contains(last) { return true }
            // What is said in quotation marks begins anew, and what is closed says nothing.
            guard last.isWhitespace || "()[]{}".contains(last) || "\"'”’»".contains(last) && !opens(rest) else { return false }
            rest.removeLast()
        }
        return false
    }

    private static func startingSmall(_ text: String, behind line: Substring, _ isKnown: (String) -> Bool) -> String {
        let word = text.prefix { $0.isLetter || "'’".contains($0) }, rest = word.dropFirst(), small = word.lowercased()
        // Not "I" and "I'm", not "API" and "GitHub", and not the letter in "plan B".
        guard word.first?.isUppercase == true, word == "A" || rest.first?.isLetter == true, !rest.contains(where: \.isUppercase),
              isKnown(small.replacing("’", with: "'")), !beginsWithAName(text, behind: line) else { return text }
        return small + text.dropFirst(word.count)
    }

    /// The dictionary has "claude" and "sam" too, so the sentence has to tell.
    private static func beginsWithAName(_ text: String, behind line: Substring) -> Bool {
        let before = line.suffix(200) + " ", sentence = String(before + text.prefix(200))
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        let start = sentence.index(sentence.startIndex, offsetBy: before.count)
        guard let kind = tagger.tag(at: start, unit: .word, scheme: .nameTypeOrLexicalClass).0 else { return false }
        return [.personalName, .placeName, .organizationName].contains(kind)
    }
}
