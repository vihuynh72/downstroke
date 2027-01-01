import NaturalLanguage
import Testing
@testable import DictationKit

@Suite struct FitTests {
    /// The dictionary of macOS is a program of its own, and on a busy machine it does not always answer.
    private static let names: Set = ["paradev", "kim", "monday", "notion"]

    private func fitted(_ text: String, _ before: String?, _ after: String? = "", isOneLine: Bool = false) -> String {
        Fit.fitted(text, before: before, after: after, isOneLine: isOneLine) { !Self.names.contains($0) }
    }

    @Test(arguments: [
        ("", "Fix the bug."), ("Hello ", "Kim."), ("Dear Sam,\n", "I hope"), ("First line.\n\n", "Second line."),
        ("Hello", " Kim."), ("It rains.", " We go."), ("Really?", " Yes."), ("Two things:", " First, tea."), ("Nice 👍", " See you."),
        ("He said (", "hello."), ("He said “", "Hello."), ("He said \"", "Hello."), ("\"", "Hello."), ("He said \"Hi.\"", " We go."), ("Ask @", "Kim."),
        ("Open /", "Users"), ("It costs $", "50."),
    ]) func putsASpaceWhereOneBelongs(before: String, written: String) {
        #expect(fitted(written.trimmingCharacters(in: .whitespaces), before) == written)
    }

    @Test(arguments: [
        ("I want you to ", "Fix the bug.", "fix the bug."), ("I want you to", "Fix the bug.", " fix the bug."), ("We need tea,", "And milk.", " and milk."),
        ("It costs 50", "And more.", " and more."), ("He said \"hi\" ", "And left.", "and left."), ("Sam (my brother) ", "Will come.", "will come."),
        ("This is nice (", "And so on", "and so on"), ("a well-", "Known man", "known man"), ("this - ", "That", "that"), ("We have ", "A plan.", "a plan."),
        ("so ", "Let’s go.", "let’s go."), ("It rains. ", "We go.", "We go."), ("Two things: ", "First, tea.", "First, tea."), ("He said, \"", "Hello.", "Hello."),
        // The line counts, and not what stands above it.
        ("Dear Sam,\n", "We go.", "We go."), ("Milk and\n  ", "Tea", "Tea"), ("- ", "Milk", "Milk"), ("Milk\n2) ", "Tea", "Tea"), ("3. ", "Tea", "Tea"),
    ]) func goesOnSmallInTheMiddleOfASentence(before: String, text: String, written: String) { #expect(fitted(text, before) == written) }

    @Test(arguments: [
        ("I will be there at 5", "I will be there at 5", ". Save me a seat"), ("Hi Sam. See you", "See you", ". Save me a seat"),
        // Typed by hand, or ended with a sign of its own.
        ("Can you", "I will be there at 5", " save me a seat"), ("Are you there?", "Are you there?", " Save me a seat"), ("", "", "Save me a seat"),
    ]) func aMessageThatGoesOnGetsItsFullStop(before: String, last: String, written: String) {
        #expect(Fit.fitted("Save me a seat", before: before, after: "", last: last) { _ in true } == written)
    }

    @Test(arguments: ["I think so.", "I'm here.", "I’ll go.", "API keys", "GitHub is down.", "B is better.", "Paradev is down.", "Monday works.", "Notion has it.", "iPhone or not", "50 of them"])
    func neverChangesNames(text: String) { #expect(fitted(text, "and ") == text) }

    /// The dictionary has these in small letters too.
    @Test(.enabled(if: NLTagger.availableTagSchemes(for: .word, language: .english).contains(.nameTypeOrLexicalClass)), arguments: [
        ("Please ask", "Claude to look at it."), ("I talked to", "Sam about it."), ("Look for it on", "Google first."), ("We fly to", "San Francisco tomorrow."),
    ]) func aSentenceTellsWhatIsAName(before: String, text: String) { #expect(fitted(text, before) == " " + text) }

    @Test(arguments: [
        ("I think ", "The plan.", " is good", "the plan"), ("I think ", "The plan.", "is good", "the plan "), ("I think ", "The plan.", ".", "the plan"),
        ("We (", "The team.", ") go.", "the team"), ("I saw ", "My friend.", " Kim", "my friend"), ("It rained. ", "We were wet.", " We went home.", "We were wet."),
        ("It rained. ", "We were wet.", "We went home.", "We were wet. "), ("I think ", "The plan?", " is good", "the plan?"), ("I think ", "And so on...", " is good", "and so on..."),
        ("I think ", "The plan.", "  \nNext line", "the plan."), ("", "Hello.", "\nNext line", "Hello."),
    ]) func leavesTheFullStopOutWhenTheLineGoesOn(before: String, text: String, after: String, written: String) { #expect(fitted(text, before, after) == written) }

    /// "Invoice." finds nothing.
    @Test(arguments: [
        ("", "Invoice.", "", "Invoice"), ("Invoices of ", "Kim.", "", "Kim"), ("", "The budget, and Kim.", "", "The budget, and Kim"), ("", "Invoice.", nil, "Invoice"),
        ("", "Really?", "", "Really?"), ("", "And so on...", "", "And so on..."), ("", "It rains. We go.", "", "It rains. We go."), ("It rains. ", "We go.", "", "We go."),
        ("", "He said \"Hi.\" And left.", "", "He said \"Hi.\" And left."), ("", "We were wet.", " We went home.", "We were wet."),
    ] as [(String, String, String?, String)]) func oneSentenceHasNoFullStopInAFieldOfOneLine(before: String, text: String, after: String?, written: String) {
        #expect(fitted(text, before, after, isOneLine: true) == written)
    }

    @Test(arguments: ["Fix the bug.", "", " a b", "\n", ", and so on"]) func changesNothingWhenTheAppSaysNothing(text: String) { #expect(fitted(text, nil, nil) == text) }

    @Test func marksStandRightBehindAWord() {
        #expect(fitted(", and so on.", "We go") == ", and so on." && fitted("?", "Really") == "?")
    }
}
