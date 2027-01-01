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

    /// The recognizer gave up in a long silence, or somebody was in another app for a while.
    @Test func whatWasSaidBeforeItStoppedStays() {
        var all = Utterances(after: "Hey Tom.")
        all.close()
        all.hear("Hey, are you there", isOver: false)
        #expect(all.text == "Hey Tom. Hey, are you there")
        all.close()
        all.close()
        all.hear("It is late", isOver: true)
        #expect(all.text == "Hey Tom. Hey, are you there It is late")
    }

    @Test func theLastPartIsGivenOnceMoreAtTheEnd() {
        var all = Utterances()
        for (text, isOver) in [("It works.", true), ("That is", false), ("That is all", true), ("That is all", true)] { all.hear(text, isOver: isOver) }
        #expect(all.text == "It works. That is all")
        for (text, isOver) in [("That", false), ("That is all", true)] { all.hear(text, isOver: isOver) }
        #expect(all.text == "It works. That is all That is all")
    }

    @Test func nothingStandsThereTwice() {
        #expect(text(("I want to go home", true), ("I want to go home and then sleep", true)) == "I want to go home and then sleep")
    }
}
