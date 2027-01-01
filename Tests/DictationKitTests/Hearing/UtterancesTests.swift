import Testing
@testable import DictationKit

@Suite struct UtterancesTests {
    private func text(_ heard: (String, isOver: Bool)...) -> String {
        var all = Utterances()
        for (text, isOver) in heard { all.hear(text, isOver: isOver) }
        return all.text
    }

    @Test func wordsBecomeOneSentence() {
        #expect(text(("I", false), ("I want", false), ("I want tea", false)) == "I want tea")
        #expect(text(("I want two", false), ("I want to go", true)) == "I want to go")
    }

    /// After a pause only the new words come.
    @Test func whatWasSaidBeforeAPauseStays() {
        #expect(text(("I want to go home.", true), ("And", false), ("And then sleep.", true)) == "I want to go home. And then sleep.")
        #expect(text(("I want to go home", false), ("And", false), ("And then sleep", false)) == "I want to go home And then sleep")
    }

    @Test func nothingStandsThereTwice() {
        #expect(text(("I want to go home", true), ("I want to go home and then sleep", true)) == "I want to go home and then sleep")
    }
}
