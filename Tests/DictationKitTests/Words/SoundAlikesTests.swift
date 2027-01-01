@testable import DictationKit
import Testing

@Suite struct SoundAlikesTests {
    /// The words in here that the dictionary of macOS does not know. It is a program of its own, and on a busy machine it does not always
    /// answer.
    private static let unknown: Set = [
        "Bolarson", "Cogney", "Cogni", "Klohd", "Larsson", "Marisole", "Ngayan", "Ortega", "Peradiv", "Quynh", "Summa", "Supabase", "Superbase", "bo", "bolarson",
        "cogne", "cognee", "cogney", "cogni", "friday", "jose", "kevin", "klohd", "koma", "kors", "kumar", "larsen", "larson", "larsson", "marisol", "marisole",
        "ngayan", "nguyen", "ortega", "paradef", "paradev", "paris", "peradiv", "quinn", "quynh", "rg", "san", "secton", "subqs", "summa", "supabase", "superbase",
        "swiftui", "thursday", "tuesday", "twain", "vercel", "vexo",
    ]
    static let isKnown: @Sendable (String) -> Bool = { !unknown.contains($0) }
    private let names = SoundAlikes(["Cognee", "Paradev", "Clear Dive", "Granola", "Nguyen", "Bo Larsen", "Supabase", "Quynh", "Marisol", "Svelte", "Vexo", "Notion"], isKnown: isKnown)
    /// All of them are what the speech models have written for a voice that said the name.
    @Test(arguments: [
        ("Put it into Cogni, and into Cogney.", "Put it into Cognee, and into Cognee."),
        ("The paradef site is down again.", "The Paradev site is down again."),
        ("Professor Ngayan moved the exam to Thursday.", "Professor Nguyen moved the exam to Thursday."),
        ("We store everything in Superbase and deploy it.", "We store everything in Supabase and deploy it."),
        ("Send them to B. Larsson.", "Send them to Bo Larsen."), ("Send them to Bolarson.", "Send them to Bo Larsen."),
        ("Vexo and cogni both keep memories.", "Vexo and Cognee both keep memories."),
        ("Cogni's page is empty.", "Cognee's page is empty."),
        // Only one of the names.
        ("Ask Larsson about it.", "Ask Larsen about it."),
    ]) func findsTheName(heard: String, meant: String) { #expect(names.corrected(heard) == meant) }

    /// What exists was perhaps meant, whatever it sounds like and however it is written. That takes more than the sound.
    @Test(arguments: [
        "I live in San Jose.", "We moved to Google Cloud last year.", "The data is in the Cloud now.", "Upload it to the cloud.",
        "There is a clock on the wall.", "Mark Twain wrote it.", "I met Quinn in Paris.", "I will call you, and we will talk.", "Ask Will about it.", "Ask clouds about it.",
        // Somebody who is not on the list, and has a name like one who is.
        "I met Marisol Larsson today.",
    ]) func leavesWhatExists(text: String) {
        #expect(SoundAlikes(["Joyce", "Claude", "Marc", "Quynh", "Will", "Larsen"], isKnown: Self.isKnown).corrected(text) == text)
    }

    /// Except where somebody has to stand.
    @Test(arguments: [("Ask cloud to fix it.", "Ask Claude to fix it."), ("Can clock read this page?", "Can Claude read this page?"), ("I gave it to clock, and it worked.", "I gave it to Claude, and it worked."),
                      ("Then clock said that it is done.", "Then Claude said that it is done.")]) func findsANameWhereOneHasToStand(heard: String, meant: String) {
        #expect(SoundAlikes(["Claude"], isKnown: Self.isKnown).corrected(heard) == meant)
    }

    @Test func anAbbreviationIsOnlyFoundByItsLetters() {
        let names = SoundAlikes(["ASGC OS", "RCC"], misheard: ["RCC": ["RTC"]], isKnown: { !["asgc", "rcc", "rtc", "Arkk", "arkk"].contains($0) })
        #expect(names.corrected("Can ask do that? Tell ask that Arkk and rcc met at the RTC.") == "Can ask do that? Tell ask that Arkk and RCC met at the RCC.")
    }

    private let misheard = SoundAlikes(["Claude", "Claude Code", "Claude in Chrome", "ElevenLabs", "em dashes", "SubQ", "Archie", "Bright Data", "Google Cloud", "Resend"], misheard: [
        "Claude": ["clock", "cloud", "Klohd"], "Claude in Chrome": ["clot in Chrome"], "ElevenLabs": ["11 lab", "11 labs", "11eleven"], "em dashes": ["M dashes"], "SubQ": ["sub-Qs"],
        "Archie": ["RG"], "Bright Data": ["right data"],
    ], isKnown: isKnown)

    /// The person's own list says how a name is misheard, and so it counts wherever the name can stand.
    @Test(arguments: [
        ("I think clock is right, and cloud too.", "I think Claude is right, and Claude too."), ("Open clock in the terminal.", "Open Claude in the terminal."),
        ("My Clock account is empty.", "My Claude account is empty."), ("Then start a new clock session.", "Then start a new Claude session."),
        ("What does clock's answer say?", "What does Claude's answer say?"), ("The clock code window is frozen.", "The Claude Code window is frozen."),
        ("Ask the Klohd code team.", "Ask the Claude Code team."), ("Open clot in Chrome.", "Open Claude in Chrome."), ("Is 11 labs down? Then 11eleven is out, and 11 lab as well.", "Is ElevenLabs down? Then ElevenLabs is out, and ElevenLabs as well."),
        ("Write it without M dashes.", "Write it without em dashes."), ("The sub-Qs are done.", "The SubQ are done."), ("RG knows it.", "Archie knows it."), ("It works with right data.", "It works with Bright Data."),
    ]) func aListedSpellingCounts(heard: String, meant: String) { #expect(misheard.corrected(heard) == meant) }

    @Test(arguments: [
        "There is a clock on the wall.", "We need a much better clock for that.", "Sam's clock is broken.", "Please clock in at nine.", "I have to clock out early today.", "You can clock them.", "She bought two clocks.",
        "Deploy it to the cloud.", "Cloud storage is expensive.", "We use Google Cloud and Oracle Cloud.", "Is it the right data?", "Please resend it.",
    ]) func leavesAClearEverydayWord(text: String) { #expect(misheard.corrected(text) == text) }

    @Test func knowsWhetherATextBeginsWithAName() {
        #expect(["Claude is right.", "Claude Code's window is frozen.", "Bright Data, please.", "Resend"].allSatisfy(misheard.stand(atTheStartOf:)))
        #expect(!["Bright colors are nice.", "Claudette is here.", "I asked Claude.", ""].contains(where: misheard.stand(atTheStartOf:)))
    }

    /// They count for one text, also when only one part of the name is said. Everyday words on the screen are no names.
    @Test func findsTheNamesOnTheScreen() {
        let names = SoundAlikes(["Cognee"], onScreen: ["Marisol Ortega", "Open Settings", "Summer"], isKnown: Self.isKnown)
        #expect(names.corrected("Ask Marisole and cogni in Summa.") == "Ask Marisol and Cognee in Summa.")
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
