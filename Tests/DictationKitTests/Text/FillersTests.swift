@testable import DictationKit
import Testing

@Suite struct FillersTests {
    /// As it is used: the fillers first, then what was said twice.
    private func tidied(_ text: String) -> String { Stumbles.removed(from: Fillers.removed(from: text)) }

    @Test(arguments: [
        ("Um, I think we should go.", "I think we should go."), ("So, like, it works.", "So it works."), ("It's, like, slow.", "It's slow."), ("Like, like, the thing is broken.", "The thing is broken."),
        ("So, you know, I went home.", "So I went home."), ("I was thinking, uh, about lunch.", "I was thinking about lunch."), ("We could, er, try again tomorrow.", "We could try again tomorrow."),
        ("Hmm, that is strange.", "That is strange."), ("The build is um broken.", "The build is broken."), ("I need to, uh, call the bank.", "I need to call the bank."),
        ("Are you coming, um?", "Are you coming?"), ("Send it today, um.", "Send it today."), ("Uh, yes, that is right.", "Yes, that is right."), ("Yes, um, I will be there.", "Yes, I will be there."),
        ("Hi Sam, um, could you check this?", "Hi Sam, could you check this?"), ("We bought eggs, apples, uh, pears, and milk.", "We bought eggs, apples, pears, and milk."),
        ("When you are done, um, send me the file.", "When you are done, send me the file."), ("I mean, the color is fine.", "The color is fine."), ("And, I mean, who would know?", "And who would know?"),
        ("You know, I think it is ready.", "I think it is ready."), ("The app is, kind of, slow today.", "The app is slow today."), ("It was, sort of, a surprise.", "It was a surprise."),
        ("I want, like, like, the blue one.", "I want the blue one."), ("It is, um, uh, almost done.", "It is almost done."), ("Um, um, hello there.", "Hello there."),
        ("That is done. Um, what is next?", "That is done. What is next?"), ("That is done. Um. What is next?", "That is done. What is next?"), ("Like, I don't think so.", "I don't think so."),
        ("We, you know, we should leave early.", "We should leave early."), ("I went to the, um, the store.", "I went to the store."), ("We need a, um, we need the other one.", "We need the other one."),
        ("Um, iPhone users can wait.", "iPhone users can wait."), ("I was going to, um...", "I was going to..."),
        // The comma that a correction needs stays.
        ("Meet at three, um, no, four.", "Meet at three, no, four."), ("Call Bob, uh, sorry, Rob.", "Call Bob, sorry, Rob."), ("Meet at three, um, I mean, four.", "Meet at three, I mean, four."),
        ("Here is the list: um, eggs.", "Here is the list: eggs."), ("I like, like, you.", "I like you."),
        ("I love cats, um, dogs are fine.", "I love cats, dogs are fine."),
        ("I, um, like it.", "I like it."), ("I was done, um, but he stayed.", "I was done, but he stayed."), ("As I said, um, it depends.", "As I said, it depends."),
    ]) func fillersGo(said: String, meant: String) { #expect(tidied(said) == meant) }

    @Test(arguments: [
        "I like it.", "It looks like rain.", "I want something like that.", "Do you know him?", "What kind of car is it?", "I mean it.", "Show me the sort of files you mean.",
        "You know what I mean?", "Like I said, it is fine.", "I would like to go.", "If you like, we can go.", "Do what you like.", "Some sort of error came up.",
        "It is the kind of thing I love.", "If you know, you know.", "The ER was full.", "He went to UM last year.", "Uh-huh, that works.", "Uh-oh, it broke.", "Uh huh.",
        "Hmm?", "Hmm.", "Type the word \"um\" here.", "The umbrella is by the door.", "I mean what I say.", "That is what I mean.", "Monday, I mean, Tuesday.",
        "Let's meet at three. I mean, four.", "It costs, like, ten dollars.", "It takes, like, 20 minutes.", "And I was, like, no way.", "And, like, I said, it is done.",
        "It works, sort of, but it is slow.", "Yes, sort of, we did.", "Kind of, yeah.", "As, you know, the deadline is close.", "It's broken, you know.", "I like apples, like most people.",
        "Bring snacks, like, chips and soda.", "We need apps, like, Notion.", "You know, right?",
        "She looks just like her mom.", "How would you like it?", "Unlike last time, it worked.", "Tell me if you know, please.", "What do you mean, like this?", "Run it like this, please.", "Like, share, and subscribe.", "",
    ]) func whatMeansSomethingStays(text: String) { #expect(tidied(text) == text) }
}
