@testable import DictationKit
import Foundation
import Testing

@Suite struct HandFixTests {
    /// What came with the app, and what the keyboard has learned itself.
    private let bundled = Words(file: .temporaryDirectory.appending(path: "\(UUID()).txt")), own = Words(file: .temporaryDirectory.appending(path: "\(UUID()).txt"))
    private var known: HandFix.Names { HandFix.names(in: [own, bundled]) { !["bavika", "bhavika"].contains($0.lowercased()) } }

    /// A text was written, and they have changed it with the keyboard so that this stands there.
    private func fixed(_ written: String, _ stands: String) -> HandFix {
        var fix = HandFix()
        fix.wrote(written)
        fix.changed(to: stands)
        return fix
    }

    @Test func learnsANameOnceForEachText() {
        var fix = fixed("I asked Bavika about the room.", "I asked Bhavika about the room.")
        #expect(fix.goOn(known, into: own) == ["Bhavika"] && fix.goOn(known, into: own) == nil)
        #expect(own.all == ["Bhavika"] && known.alikes.corrected("Ask Bavika.") == "Ask Bhavika.")
    }

    @Test func learnsFromThePartThatItSees() {
        var fix = fixed("The room is booked for Friday. We still need chairs and a screen for the talk. Bavika will bring the food.", "Bhavika will bring the food.")
        #expect(fix.goOn(known, into: own) == ["Bhavika"])
    }

    /// A sent message leaves the field empty, and what stood there before counts.
    @Test func learnsWhenTheTextIsSent() {
        var fix = fixed("Thanks, Bavika.", "Thanks, Bhavika.")
        #expect(fix.emptied(known, into: own) == ["Bhavika"])
    }

    /// With everything deleted they are about to write it again, and once it was sent whatever comes next is another text.
    @Test func waitsWhileTheyWriteItAnew() {
        var fix = fixed("Ask Bavika", "Ask Bav")
        fix.changed(to: "")
        #expect(fix.emptied(known, into: own) == nil)
        fix.changed(to: "Ask Bhavika")
        #expect(fix.goOn(known, into: own) == ["Bhavika"])
        var sent = fixed("Ask Bavika.", "Ask Bavika!")
        #expect(sent.emptied(known, into: own) == nil)
        sent.changed(to: "Ask Bhavika.")
        #expect(sent.goOn(known, into: own) == nil)
    }

    @Test(arguments: ["I asked Bavika about the room.", "I asked Bavika about the room. See you there!", "Something else altogether.", "I asked her about the room."])
    func learnsNothingFromOtherChanges(stands: String) {
        var fix = fixed("I asked Bavika about the room.", stands)
        #expect(fix.goOn(known, into: own) == nil && own.all.isEmpty)
    }

    /// A name that came with the app is not new, but how it was heard is.
    @Test func mergesWhatCameWithTheApp() {
        bundled.learn("Bhavika")
        bundled.learn("Cognee", misheard: "Cogni")
        var fix = fixed("Bavika uses Cogni.", "Bhavika uses Cognee.")
        #expect(fix.goOn(known, into: own) == [])
        own.learn("Paradev")
        #expect(known.all.sorted() == ["Bhavika", "Cognee", "Paradev"] && known.alikes.corrected("Bavika likes Cogni.") == "Bhavika likes Cognee.")
    }
}
