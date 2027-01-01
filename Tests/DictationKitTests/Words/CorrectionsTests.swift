@testable import DictationKit
import Testing

@Suite struct CorrectionsTests {
    /// What has a question mark counts only after the second time, because it can be a change of mind or a typing mistake.
    @Test(arguments: [
        ("Put it into Cogni and ask Quinn about it.", "Put it into Cognee and ask Quynh about it.", ["Cognee: Cogni", "Quynh: Quinn?"]),
        ("The Parade F site is down.", "Hello! The Paradev site is down. Bye.", ["Paradev: Parade F"]),
        ("Send them to B. Larson.", "Send them to Bo Larsen.", ["Bo Larsen: B. Larson"]),
        ("It runs on for sell.", "It runs on Vercel.", ["Vercel: for sell"]),
        ("Ask clock about it.", "Ask Claude about it!", ["Claude: clock?"]), ("Look at the next section again.", "Look at the next secton again.", ["secton: section?"]),
        // Together with its neighbour it is clear, if the list knows the name.
        ("Ask clock code about it.", "Ask Claude Code about it.", ["Claude Code: clock code"]), ("We use right data.", "We use Bright Data.", ["Bright Data: right data?"]),
        // "Of course" needs its "course".
        ("Ask course about it.", "Ask Kors about it.", ["Kors"]), ("It works because it is small.", "It works becuase it is small.", []),
        ("Is there a way to get their car?", "Is their a way to get there car?", []),
        ("We meet at three.", "We meet at four, and Marisol comes too.", []),
        // Another day, another number, more of the same name, and a name that only belongs to somebody now.
        ("We meet on Tuesday.", "We meet on Thursday.", []), ("It starts in 2026.", "It starts in 2027.", []),
        ("I build it with Swift.", "I build it with SwiftUI.", []), ("Ask Cognee about it.", "Ask Cognee's team about it.", []),
        ("It rains.", "Something else is here now.", []), ("It rains.", "", []), ("", "Cognee", []),
        ("Put it into Cognee.", "Put it into Cognee", []),
    ] as [(String, String, [String])]) func learnsFromWhatThePersonPutsRight(typed: String, now: String, names: [String]) {
        let found = SoundAlikes(["Claude Code"], isKnown: SoundAlikesTests.isKnown).learned(from: typed, to: now)
        #expect(found.map { one in one.misheard.map { "\(one.name): \($0)\(one.isSure ? "" : "?")" } ?? one.name } == names)
    }

    @Test func learnsNothingFromANewTextAndAtMostFiveNamesFromOne() {
        let names = SoundAlikes([], isKnown: SoundAlikesTests.isKnown)
        #expect(names.learned(from: "I think we should ask clock about the new page because the old one is slow.", to: "Claude is slow today. I wonder about the reason.").isEmpty)
        let pairs = [("Cogni", "Cognee"), ("Peradiv", "Paradev"), ("koma", "Kumar"), ("Ngayan", "Nguyen"), ("Superbase", "Supabase"), ("Larson", "Larsen")]
        func text(_ names: [String]) -> String { names.map { "We ask \($0) about the page and about the plan." }.joined(separator: " ") }
        #expect(names.learned(from: text(pairs.map(\.0)), to: text(pairs.map(\.1))).map(\.name) == pairs.prefix(5).map(\.1))
    }
}
