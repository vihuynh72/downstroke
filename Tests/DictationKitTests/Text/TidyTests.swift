@testable import DictationKit
import Foundation
import Testing

/// Nothing in here needs the model of macOS: it is not on every machine.
@Suite struct TidyTests {
    private let names = SoundAlikes(["Claude", "Notion"], misheard: ["Claude": ["clock"]]) { _ in true }
    private let tidy = Tidy(habits: URL(filePath: "/nobody has counted"))

    @Test(arguments: [
        ("I want to, I want to go home early.", "I want to go home early."), ("The the button does not work.", "The button does not work."), ("So the, the idea is that it learns.", "So the idea is that it learns."),
        ("I think we, I think the best way is to wait.", "I think the best way is to wait."), ("We need a, we need the other one.", "We need the other one."),
        ("I want to. I want to go home.", "I want to go home."), ("Yeah, it fe it feels like the old one.", "Yeah, it feels like the old one."),
        ("Look at the, at the file, and find out why the bar, why the bar still says it.", "Look at the file, and find out why the bar still says it."), ("It is too small, so, so make it bigger.", "It is too small, so make it bigger."),
        ("And now it, like, it always asks again.", "And now it always asks again."), ("Okay, that's, that's it. And, find out why.", "Okay, that's it. And find out why."),
        ("I think it is, no, wait. I am sure that it is the bar.", "I am sure that it is the bar."),
    ]) func falseStartsGo(said: String, meant: String) { #expect(Stumbles.removed(from: said) == meant) }

    @Test(arguments: [
        "I know that that is not easy.", "I had had enough of it.", "Log in in the browser.", "If you see it, it means that it works.", "It was very, very good.", "Thank you, thank you for all of it.",
        "Do it again and again and again until it passes.", "New York, New York is a song.", "Call 12 34 12 34 if you can.", "I came, I saw, I conquered.", "You were right, I was right.", "No, no, that is fine.", "",
        "If you click it, it opens.", "It was so, so good.", "That is what it is for. For example, you could call.", "You can come and, if you want, bring a friend.",
    ]) func whatIsMeantTwiceStays(text: String) { #expect(Stumbles.removed(from: text) == text) }

    @Test(arguments: [
        ("Let's meet at three, no, four.", "Let's meet at four."), ("We need five, no, six chairs for the meeting.", "We need six chairs for the meeting."),
        ("Tell her that I will be ten minutes late, no, fifteen.", "Tell her that I will be fifteen minutes late."), ("The meeting is on Monday, I mean Tuesday, at ten.", "The meeting is on Tuesday, at ten."),
        ("Put it on the left, sorry, on the right side.", "Put it on the right side."), ("Take the first left at the lights, no, the second left.", "Take the second left at the lights."),
        ("Write a test for the parser. Sorry, for the lexer.", "Write a test for the lexer."), ("Is the meeting on Monday? No, on Tuesday.", "Is the meeting on Tuesday?"),
        ("Remove the last line. Sorry, I meant the first line.", "Remove the first line."), ("Make the title bigger, no, smaller, and center it.", "Make the title smaller, and center it."), ("Let's ship it on Thursday. Actually, let's ship it on Friday.", "Let's ship it on Friday."),
    ]) func aPlainCorrectionNeedsNoModel(said: String, meant: String) async {
        #expect(SpokenCorrections.pieces(of: said).map(\.mayBeWrong) == [true] && PlainCorrections.carriedOut(said) == meant && SpokenCorrections.isFaithful(meant, to: said))
    }

    @Test(arguments: ["I think we should use React. Actually, no, let's use Svelte.", "It should be green. No, wait, make it gray.", "She knows it, I mean she wrote it."])
    func theOthersAreLeftToTheModel(said: String) { #expect(!SpokenCorrections.pieces(of: said).filter(\.mayBeWrong).isEmpty && PlainCorrections.carriedOut(said) == nil) }

    /// Nobody touches a sentence without a correction, however long the text is.
    @Test func asksOnlyWithASignOfACorrection() {
        for text in ["No, I don't want that.", "Sorry, I am late.", "There is no time, sorry.", "I actually like it.", "The build works now. Actually, it works better than before.", "Is it ready? No, not yet.",
                     "I would rather wait, no matter how long it takes.", "It worked yesterday. No idea what changed.", "I was wrong. Sorry, that was my mistake.", "I can't, sorry. Two will do it.",
                     "It is fine, actually. No problem at all.", "Please, wait for me.", "I paid, sorry for the delay.", "I like coffee. No, I don't want that.", ""] {
            #expect(SpokenCorrections.pieces(of: text).filter(\.mayBeWrong).isEmpty, "\(text)")
        }
        let long = "It rains. We meet at 3, no, 4. Then we go home.\nThe door is red. Sorry, blue. Bye."
        #expect(SpokenCorrections.pieces(of: long).filter(\.mayBeWrong).map(\.text) == ["We meet at 3, no, 4. ", "The door is red. Sorry, blue. "] && SpokenCorrections.pieces(of: long).map(\.text).joined() == long)
    }

    /// With the time used up nobody asks the model any more.
    @Test func whatTakesTooLongStaysAsItWasSaid() async {
        let said = "I think we should use React. Actually, no, let's use Svelte."
        #expect(await tidy.tidied(said, for: .chat, names: names, within: .zero) == said)
    }

    /// A small model can keep the wrong half, answer the text, make something up or turn the meaning around.
    @Test func takesOnlyTheirOwnWords() {
        let said = "Let's meet at three. Sorry, four.", button = "Can we make the button green instead of blue? Actually, no, leave it blue."
        #expect(SpokenCorrections.isFaithful("Let's meet at four.", to: said) && SpokenCorrections.isFaithful(said, to: said))
        for wrong in ["Let's meet at three.", "Let's meet at eleven."] { #expect(!SpokenCorrections.isFaithful(wrong, to: said)) }
        #expect(SpokenCorrections.isFaithful("I think we should use Svelte.", to: "I think we should use React. Actually, no, let's use Svelte."))
        #expect(!SpokenCorrections.isFaithful("Can we make the button blue instead of green? Actually, no, leave it blue.", to: button))
        #expect(!SpokenCorrections.isFaithful("Paris", to: "What is it? Sorry, what is the capital of France?"))
        #expect(!SpokenCorrections.isFaithful("Four.", to: said + " It would be nice if everybody could bring something to eat."))
    }

    @Test(arguments: [
        (PlaceKind.shell, "Git status.", "git status"), (.shell, "Clock resume.", "claude resume"), (.shell, "Cd ..", "cd .."), (.code, "Load the the page. Then ask clock.", "load the the page. Then ask Claude"),
        (.code, "Notion is down.", "Notion is down"), (.code, "I know.", "I know"), (.code, "URL of the page.", "URL of the page"),
        (.chat, "First this, new line, then that. New paragraph. Bye.", "First this,\nThen that.\n\nBye."), (.promptInTerminal, "Fix it. New line. Test it.", "Fix it. Test it."), (.text, "It adds a new line, always.", "It adds a new line, always."),
        (.promptInTerminal, "Ask clock to, ask clock to fix it at three, no, four.", "Ask Claude to fix it at four."), (.chat, "", ""),
        (.mail, "Hi Sam, could you send it on Monday, no, Tuesday? Thanks, Kim.", "Hi Sam,\n\nCould you send it on Tuesday?\n\nThanks,\nKim"),
    ]) func thePlaceDecides(kind: PlaceKind, heard: String, written: String) async { #expect(await tidy.tidied(heard, for: kind, names: names) == written) }

    /// `share` is how many of their messages end with a full stop.
    @Test(arguments: [
        (nil, "Yes.", "Yes"), (nil, "I will be there at 5. Save me a seat.", "I will be there at 5. Save me a seat."), (0.6, "Yes.", "Yes."),
        (0.1, "I will be there at 5. Save me a seat.", "I will be there at 5. Save me a seat"), (0.1, "I use version 2.1.", "I use version 2.1"),
        (0.1, "Are you coming?", "Are you coming?"), (0.1, "Wait...", "Wait..."), (0.1, "See you at 5 p.m.", "See you at 5 p.m."),
    ] as [(Double?, String, String)]) func aMessageEndsTheWayTheyEndThem(share: Double?, heard: String, written: String) async throws {
        let habits = URL.temporaryDirectory.appending(path: "\(UUID()).json"), tidy = Tidy(habits: habits)
        defer { try? FileManager.default.removeItem(at: habits) }
        if let share { try Data(#"{ "chat": { "startsSmall": 0.1, "endsWithStop": \#(share), "texts": 1372 } }"#.utf8).write(to: habits) }
        #expect(await tidy.tidied(heard, for: .chat, names: names) == written)
        for kind in [PlaceKind.prompt, .text] { #expect(await tidy.tidied(heard, for: kind, names: names) == heard) }
    }
}
