@testable import DictationKit
import Testing

@Suite struct SoundAlikesTests {
    /// The words in here that the dictionary of macOS does not know. It is a program of its own, and on a busy machine it does not always
    /// answer.
    private static let unknown: Set = [
        "Bolarson", "Cogney", "Cogni", "Larsson", "Marisole", "Ngayan", "Ortega", "Peradiv", "Quynh", "Summa", "Supabase", "Superbase", "bo", "bolarson", "cogne", "cognee",
        "cogney", "cogni", "friday", "jose", "kevin", "koma", "kors", "kumar", "larsen", "larson", "larsson", "marisol", "marisole", "ngayan", "nguyen", "ortega", "paradef",
        "paradev", "paris", "peradiv", "quinn", "quynh", "san", "secton", "summa", "supabase", "superbase", "swiftui", "thursday", "tuesday", "twain", "vercel", "vexo",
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
        "I live in San Jose.", "We moved to Google Cloud last year.", "The data is in the Cloud now.", "Upload it to the cloud.", "Ask clock about it.",
        "There is a clock on the wall.", "Mark Twain wrote it.", "I met Quinn in Paris.", "I will call you, and we will talk.", "Ask Will about it.",
        // Somebody who is not on the list, and has a name like one who is.
        "I met Marisol Larsson today.",
    ]) func leavesWhatExists(text: String) {
        let names = SoundAlikes(["Joyce", "Claude", "Marc", "Quynh", "Will", "Larsen"], misheard: ["Claude": ["clock", "cloud"]], isKnown: Self.isKnown)
        #expect(names.corrected(text) == text)
    }

    /// With a spelling that was put right before, it need not even sound like the name.
    @Test func knowsHowANameWasMisheard() {
        let names = SoundAlikes(["Kumar", "Claude", "Claude Code"], misheard: ["Kumar": ["Goma"], "Claude": ["Klohd"]], isKnown: { !["Goma", "goma", "Klohd", "klohd"].contains($0) })
        #expect(names.corrected("Ask Goma whether the Klohd code session is open.") == "Ask Kumar whether the Claude Code session is open.")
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
