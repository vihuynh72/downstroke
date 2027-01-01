@testable import DictationKit
import Testing

@Suite struct OnScreenTests {
    /// What the dictionary of macOS does not know, in small letters, and what it does not know with a capital letter either.
    private static let unknown: Set = ["nkechi", "obiora", "joaquín", "quillon", "proj-quillon", "opentext", "opentext.swift", "maxy", "last.frame.maxy", "phở", "xuân", "nhé", "nkeshi", "helicase", "dmitri", "łukasz", "sara", "sarah", "phillip", "felipe"]
    private static let noWords: Set = ["Mkechi", "mkechi", "Quillan", "quillan", "textswift", "opentextswift", "viewswift", "Siomara", "siomara", "Clavio", "clavio", "worktrees", "Qwen", "qwen", "cogni", "Cogni", "Cogney", "cogney", "Gatlin", "gatlin",
                                        "Razak", "razak", "Lukas", "lukas"]
    private static let isKnown: @Sendable (String) -> Bool = { !unknown.contains($0) && !noWords.contains($0) }

    @Test func findsWhatIsWorthKnowing() {
        let names = SoundAlikes.names(in: """
        Nkechi Obiora
        Nkechi Obiora: The build of proj-quillon is red since a4ce832.
        Joaquín: Look at last.frame.maxY in OpenText.swift, Quillon needs it by Friday
        Helicase opens the strands. Dmitri knows it, ask Dmitri or Łukasz.
        Me: I asked Nkeshi
        Mình đi ăn phở với Xuân nhé
        """, isKnown: Self.isKnown)
        // What the person has written themselves can be wrong, the last line is no English, and a sentence begins with any word.
        #expect(names == ["Nkechi", "Obiora", "Dmitri", "Joaquín", "maxY", "OpenText", "Quillon", "Helicase", "Łukasz", "proj-quillon", "quillon", "last.frame.maxY", "OpenText.swift", "helicase"])
    }

    /// What the speech model has written for voices that said the names.
    @Test(arguments: [
        ("Ask Mkechi for the Quillan numbers.", "Ask Nkechi for the Quillon numbers."), ("Is Joaquin coming?", "Is Joaquín coming?"),
        ("Look at open text.swift, and at opentext.swift.", "Look at OpenText.swift, and at OpenText.swift."),
        ("Siomara's lab is over, and Clavio works.", "Xiomara's lab is over, and Klaviyo works."), ("Ask Abdul Razak about it.", "Ask Abdulrazak about it."), ("Lukas will be late.", "Łukasz will be late."),
        // The dictionary knows her too, only with another spelling.
        ("Hi Sarah, can we meet on Monday?", "Hi Sara, can we meet on Monday?"),
    ]) func findsTheNamesOnTheScreen(heard: String, meant: String) {
        let names = SoundAlikes([], onScreen: ["Nkechi", "Quillon", "Joaquín", "OpenText.swift", "OpenText", "Xiomara", "Klaviyo", "Sara", "Abdulrazak", "Łukasz"]) { Self.isKnown($0) && $0 != "joaquin" && $0 != "Joaquin" }
        #expect(names.corrected(heard) == meant)
    }

    @Test(arguments: [
        "The open text is in the work tree, and it is right at most once.", "All worktrees are gone.", "Qwen4 is new, and so is Qwen 3.", "Paul said that.", "Felipe and Antonio met E. Gatlin.", "It is a clear day, so call Sam.", "Open Cogni.app again.", "Look at panel view.swift.",
    ]) func leavesEverythingElseAlone(text: String) {
        let names = SoundAlikes([], onScreen: ["OpenText", "worktree", "atMost", "isRight", "Qwen2", "paul", "Phillip", "Antonia", "Kathryn", "Klear", "Dey", "Colle", "cogni", "BarView.swift"], isKnown: Self.isKnown)
        #expect(names.corrected(text) == text)
    }

    /// Whatever stands on the screen, it changes nothing about the person's own names.
    @Test func thePersonsOwnNamesGoFirst() {
        let names = SoundAlikes(["Cognee", "Nkechi"], onScreen: ["Cogni", "Cogney", "Kogny", "Nkeshi"], misheard: ["Cognee": ["Cogni"]], isKnown: Self.isKnown)
        #expect(names.corrected("Ask Cogni and Cogney about Cognee and Nkechi.") == "Ask Cognee and Cognee about Cognee and Nkechi.")
    }
}
