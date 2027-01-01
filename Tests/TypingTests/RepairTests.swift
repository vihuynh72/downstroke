import Testing
@testable import Typing

@Suite struct RepairTests {
    private let own = ["bhavika": "Bhavika", "omw": "On my way!", "will": "Will"]

    @Test(arguments: [("helli", ["hello", "hell"], "hello"), ("london", ["London"], "London"), ("teh", ["the", "tech", "eh"], "the"), ("Tomorow", ["Tomorrow"], "Tomorrow"), ("becuase", ["because"], "because"),
                      ("didnt", ["didn't", "dint"], "didn't"), ("thankss", ["thanks"], "thanks"), ("alot", ["allot", "a lot"], "a lot"), ("i", [], "I"), ("im", ["um"], "I'm"), ("bhavika", [], "Bhavika"), ("omw", ["own"], "On my way!")])
    func aSlipIsPutRight(typed: String, guesses: [String], meant: String) { #expect(Repair.meant(by: typed, isKnown: false, own: own) { guesses } == meant) }

    /// A name or a word that the dictionary does not know stays, and so does what has capitals on purpose.
    @Test(arguments: [("Huynh", ["Hunch", "Hugh"]), ("iPhone", ["phone"]), ("SJSU", ["SJU"]), ("Bhavika", ["Bhakti"]), ("ok", ["oak", "of"]), ("gg", ["egg", "go"]), ("zzz", []), ("I", [])])
    func whatIsMeantStays(typed: String, guesses: [String]) { #expect(Repair.meant(by: typed, isKnown: false, own: own) { guesses } == nil) }

    @Test(arguments: ["will", "form", "its"]) func aKnownWordStays(typed: String) { #expect(Repair.meant(by: typed, isKnown: true, own: own) { ["from", "it's"] } == nil) }
}
