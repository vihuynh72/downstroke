@testable import DictationKit
import Testing

@Suite struct SoundAlikesTests {
    /// The words in here that the dictionary of macOS does not know. It is a program of its own, and on a busy machine it does not always
    /// answer.
    private static let unknown: Set = [
        "Bolarson", "Cogney", "Cogni", "Kiro", "Larson", "Ngayan", "Ortega", "Peradiv", "Quynh", "Supabase", "Superbase", "bo", "bolarson", "cogne", "cognee", "cogney",
        "cogni", "friday", "kevin", "kiro", "koma", "kumar", "kors", "larsen", "larson", "marisol", "ngayan", "nguyen", "ortega", "paradef", "paradev", "peradiv", "quinn",
        "quynh", "secton", "supabase", "superbase", "swiftui", "thursday", "tuesday", "vercel", "vexo",
    ]
    static let isKnown: @Sendable (String) -> Bool = { !unknown.contains($0) }
    private let names = SoundAlikes(["Cognee", "Paradev", "Clear Dive", "Granola", "Nguyen", "Bo Larsen", "Supabase", "Quynh", "Marisol", "Svelte", "Vexo", "Notion"], isKnown: isKnown)
    /// How they were misheard before.
    private let misheard = SoundAlikes(["Claude", "Claude Code", "Kiro", "Supabase", "Kumar", "Vy"], misheard: [
        "Claude": ["clock", "cloud"], "Kiro": ["hero", "zero"], "Supabase": ["super base"], "Kumar": ["koma"], "Vy": ["we"],
    ], isKnown: isKnown)

    /// All of them are what the speech models have written for a voice that said the name.
    @Test(arguments: [
        ("Put it into Cogni and ask Quinn about it.", "Put it into Cognee and ask Quynh about it."),
        ("Put it into Cogney, please.", "Put it into Cognee, please."),
        ("The Parade F site is down again.", "The Paradev site is down again."),
        ("The paradef site is down again.", "The Paradev site is down again."),
        ("Professor Ngayan moved the exam to Thursday.", "Professor Nguyen moved the exam to Thursday."),
        ("We store everything in Superbase and deploy it.", "We store everything in Supabase and deploy it."),
        ("I took the notes in granola and sent them to B. Larson.", "I took the notes in Granola and sent them to Bo Larsen."),
        ("Send them to Bolarson.", "Send them to Bo Larsen."),
        ("Vexo and cogni both keep memories.", "Vexo and Cognee both keep memories."),
        ("Cogni's page is empty.", "Cognee's page is empty."),
        ("Open clear dive. Quinn has it.", "Open Clear Dive. Quynh has it."),
        // Only one of the names.
        ("Ask Larson about it.", "Ask Larsen about it."),
    ]) func findsTheName(heard: String, meant: String) { #expect(names.corrected(heard) == meant) }

    /// Some names are everyday words. Only a capital letter in the middle of a sentence means somebody.
    @Test func leavesEverydayWordsAlone() {
        let names = SoundAlikes(["Will", "An"]) { _ in true }
        for text in ["I will call you, and we will talk.", "Will you come?", "It is an old house.", "Ask Will about it."] { #expect(names.corrected(text) == text) }
    }

    /// Where a name has to stand, an everyday word is one that was misheard.
    @Test(arguments: [
        ("Ask clock about it.", "Ask Claude about it."), ("Clock is waiting for an answer.", "Claude is waiting for an answer."),
        ("Make sure clock knows about the change.", "Make sure Claude knows about the change."), ("Ask cloud to write a test.", "Ask Claude to write a test."),
        ("I think that clock is right.", "I think that Claude is right."), ("Can clock read this page?", "Can Claude read this page?"),
        ("I gave it to clock, and it worked.", "I gave it to Claude, and it worked."), ("Open clock in the terminal.", "Open Claude in the terminal."),
        ("What does clock's answer say?", "What does Claude's answer say?"), ("My Clock account is empty.", "My Claude account is empty."),
        ("The clock code session is open.", "The Claude Code session is open."), ("Put it in hero.", "Put it in Kiro."),
        ("The super base project is paused.", "The Supabase project is paused."),
        // Nobody knows this word, so it can only be the name.
        ("The koma slides are done.", "The Kumar slides are done."),
    ]) func takesAMisheardWordForTheName(heard: String, meant: String) { #expect(misheard.corrected(heard) == meant) }

    @Test(arguments: [
        "There is a clock on the wall.", "The old wooden clock stopped.", "Sam's clock is broken.", "Set the alarm clock for seven.", "Set alarm clock for seven.",
        "Please clock in at nine.", "I have to clock out early today.", "We clock in at eight.", "She bought two clocks.", "It is three o'clock.",
        "Deploy it to the cloud.", "We use Google Cloud for that.", "Cloud storage is expensive.", "He is a hero.", "Start from zero.", "We need a better hero for that.",
        // Nobody could write this word any more if it always became the name.
        "We should talk about it, because we can.",
    ]) func leavesAnEverydayWordThatMeansItself(text: String) { #expect(misheard.corrected(text) == text) }

    /// They count for one text, also when only one part of the name is said. Everyday words on the screen are no names.
    @Test func findsTheNamesOnTheScreen() {
        let names = SoundAlikes(["Cognee"], onScreen: ["Marisol Ortega", "Open Settings", "Summer"], isKnown: Self.isKnown)
        #expect(names.corrected("Ask Marisole and cogni in summer.") == "Ask Marisol and Cognee in summer.")
        #expect(names.corrected("Please open settings.") == "Please open settings.")
        // The same spelling is better than one that sounds like it, wherever it stands.
        #expect(SoundAlikes(["Cognee"], onScreen: ["Cogne"], misheard: ["Cognee": ["Cogni"]], isKnown: Self.isKnown).corrected("Ask Cogni.") == "Ask Cognee.")
    }

    @Test(arguments: [
        "We should move the meeting to Friday because the room is taken.", "I had a notion that some granola would be nice.",
        "The parade of lights was nice, and so was the view.", "Marcel said the spelt bread is better.", "We win when we go for a queen of hearts.",
        "Can you check whether the door is locked and the lights are off?", "", "Put a little more salt in, and let it cook for 10 minutes.",
        "Is it clear? Dive in when you are ready.", "Few of us had a view of the sea, and I sent the file to Kevin.",
    ]) func leavesEverythingElseAlone(text: String) { #expect(names.corrected(text) == text) }
}
