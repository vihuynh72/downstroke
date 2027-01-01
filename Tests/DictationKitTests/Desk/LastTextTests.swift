import AppKit
import Carbon.HIToolbox
import Testing
@testable import DictationKit

/// Puts another version in the place of the last text, in a pretend field and on a clipboard of its own.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) final class LastTextTests {
    /// Does what the keys say, and lets somebody else select. Counts in UTF-16 units, as macOS does.
    private final class Field: Reader {
        var all = "", selected = 0..<0, place = Place(app: "Chat", bundle: "com.example.chat")
        /// The same with the breaks between paragraphs, where `all` does not have them.
        var value: String?
        var letsSelect = true, tells = true, takesArrows = true
        /// What the person does at that look, counted from now on, and while somebody selects.
        var atLook: (count: Int, does: (Field) -> Void)?, whileSelecting: (Field) -> Void = { _ in }
        private(set) var deletes = 0, pastes = 0, arrows = 0
        let board = NSPasteboard.withUniqueName()

        init() { place.home = Place.Element(node: AXUIElementCreateApplication(2)) }
        deinit { board.releaseGlobally() }

        private func part(_ range: Range<Int>) -> String { String(decoding: Array(all.utf16)[range], as: UTF16.self) }

        func look() -> Spot {
            atLook?.count -= 1
            if let atLook, atLook.count == 0 { atLook.does(self) }
            guard place.field == .unknown else { return Spot(place: place) }
            var spot = Spot(place: place, field: Place.Element(node: AXUIElementCreateApplication(1)))
            spot.place.field = !tells ? .text(before: nil, selection: "", after: nil)
                : .text(before: part(0..<selected.lowerBound), selection: part(selected), after: part(selected.upperBound..<all.utf16.count))
            spot.caret = tells ? selected : nil
            return spot
        }

        func exists(_ field: Place.Element) -> Bool { true }
        func text(of field: Place.Element) -> String? { tells ? value ?? all : "" }
        func counted(in field: Place.Element) -> String? { tells ? all : "" }

        func select(_ stretch: Range<Int>, in field: Place.Element) -> String? {
            guard letsSelect else { return nil }
            whileSelecting(self)
            selected = stretch
            return part(stretch)
        }

        /// Writes instead of what is selected, as the person does too.
        func write(_ text: String) {
            all = part(0..<selected.lowerBound) + text + part(selected.upperBound..<all.utf16.count)
            selected = selected.lowerBound + text.utf16.count..<selected.lowerBound + text.utf16.count
        }

        /// The person puts something right by hand and goes back to the end.
        func change(_ old: String, to new: String) {
            all = all.replacing(old, with: new)
            selected = all.utf16.count..<all.utf16.count
        }

        func take(_ event: CGEvent) {
            guard event.type == .keyDown else { return }
            switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
            case kVK_ANSI_V:
                pastes += 1
                write(DispatchQueue.main.sync { board.string(forType: .string) } ?? "")
            case kVK_RightArrow:
                arrows += 1
                if takesArrows { selected = selected.upperBound + (selected.isEmpty ? 1 : 0)..<selected.upperBound + (selected.isEmpty ? 1 : 0) }
            case kVK_Delete:
                deletes += 1
                if selected.isEmpty, let last = part(0..<selected.lowerBound).last { selected = selected.lowerBound - last.utf16.count..<selected.lowerBound }
                write("")
            default: break
            }
        }
    }

    private let field = Field()
    private lazy var desk = Desk(reader: field, keyboard: { Keyboard(v: 9, j: 38, isPlain: true) }, post: field.take, board: field.board, patience: 0.05)
    private var copied: String? { field.board.string(forType: .string) }

    /// What the field holds after "old" was written between "before" and "after", somebody has made "now" of it, and "new" was to take its place.
    @Test(arguments: [
        ("", "Look at the page.", "", "Look at the page.", "[Look at the page.]"), ("Hi. ", "Look at it.", " Bye.", "Oh, hi. Look at it. Bye, then.", "Oh, hi. [Look at it.] Bye, then."),
        ("", "Look at it.", "", "Look at it. Thanks.", "[Look at it.] Thanks."), ("", "“Hi” isn’t it", "", "\"Hi\" isn't\u{A0}it", "[\"Hi\" isn't\u{A0}it]"),
        ("", "First 🌊.\n\nSecond.", "", "First 🌊.Second.", "[First 🌊.Second.]"), ("", "First.\nSecond.", "", "First.\n\nSecond.\n", "[First.\n\nSecond.]\n"),
        // The same words twice: its own place tells which ones are meant, and without that nobody knows.
        ("Yes. ", "Yes.", "", "Yes. Yes.", "Yes. [Yes.]"), ("No. ", "Yes.", "", "Yes. No. Yes.", nil),
        ("No. Yes. ", "Yes.", "", "No. Yes. ", nil),
        // Somebody has corrected something in it.
        ("Hi. ", "Ask clock to look at the login page.", " Bye.", "Hi. Ask Claude to look at the login page. Bye.", "Hi. [Ask Claude to look at the login page.] Bye."),
        ("Hi.\u{A0}", "We meet at four on Friday.", "", "Hi. We meet at five on Monday.", "Hi. [We meet at five on Monday.]"),
        ("\u{FEFF}", "We meet at four on Friday.", "", "We meet at five on Friday.", "[We meet at five on Friday.]"),
        // Too much has changed, something else was written, or what stands around it is no longer the same.
        ("", "We meet at four on Friday.", "", "Nobody comes at four, so we stay at home.", nil), ("", "We meet at four.", "", "", nil), ("Hi. ", "We meet at four.", "", "Hi. ", nil),
        ("", "We meet at four on Friday.", "", "We meet at five on Friday. Please bring tea and some cake.", nil),
        ("Hi. ", "We meet at four on Friday.", "", "Oh, hi. We meet at five on Friday.", nil), ("", "We meet at four on Friday.", " Bye.", "We meet at five on Friday. Bye bye.", nil),
    ] as [(String, String, String, String, String?)])
    func findsTheLastTextAgain(before: String, text: String, after: String, now: String, marked: String?) {
        let stretch = LastText(text: text, spot: Spot(), around: (before, after)).stretch(in: now), units = Array(now.utf16)
        func part(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        #expect(stretch.map { part(0..<$0.lowerBound) + "[" + part($0) + "]" + part($0.upperBound..<units.count) } == marked)
    }

    @Test func putsAnotherVersionInItsPlace() async throws {
        field.board.clearContents()
        field.board.setString("my own", forType: .string)
        field.write("Hi. ")
        try await desk.insert("Please look at the login page.")
        field.write(" Thanks.")
        #expect(await desk.lastText()?.text == "Please look at the login page.")
        try await desk.replaceLast(with: "Check the login page.")
        #expect(field.all == "Hi. Check the login page. Thanks." && field.pastes == 2 && field.deletes == 0)
        // And once more.
        try await desk.replaceLast(with: "Check it.")
        #expect(field.all == "Hi. Check it. Thanks.")
        for _ in 0..<100 where copied != "my own" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(copied == "my own")
    }

    @Test func takesTheCorrectedTextAway() async throws {
        try await desk.insert("Ask clock to look at the login page.")
        field.change("clock", to: "Claude")
        #expect(await desk.lastText()?.text == "Ask Claude to look at the login page.")
        try await desk.replaceLast(with: "Claude, look at the login page.")
        #expect(field.all == "Claude, look at the login page.")
    }

    /// Some pages count their letters without the breaks between paragraphs, and whoever reads it needs them.
    @Test func tellsTheLastTextWithItsParagraphs() async throws {
        try await desk.insert("Look at the first page.\n\nThen at the last one.")
        field.change(field.all, to: "Look at the last page.Then at the last one.")
        field.value = "Look at the last page.\nThen at the last one."
        #expect(await desk.lastText()?.text == "Look at the last page.\nThen at the last one.")
    }

    @Test(arguments: ["gone", "no selecting", "a click", "typing", "another window", "password"]) func changesNothingWhenItIsNotSure(why: String) async throws {
        try await desk.insert("We meet at four.")
        let place = await desk.place()
        switch why {
        case "gone": field.change("We meet at four.", to: "Something else.")
        case "no selecting": field.letsSelect = false
        // After the look of `lastText` and two of `replaceLast`.
        case "a click": field.atLook = (4, { $0.selected = 0..<0 })
        case "typing": field.whileSelecting = { $0.all = "x" + $0.all }
        case "another window": field.place.home = Place.Element(node: AXUIElementCreateApplication(3))
        default: field.place.field = .password
        }
        let all = (why == "typing" ? "x" : "") + field.all, error: DeskError = why == "another window" ? .elsewhere : why == "password" ? .password : .lastNotFound
        #expect((await desk.lastText() == nil) == !["no selecting", "a click", "typing"].contains(why))
        await #expect(throws: error) { try await desk.replaceLast(with: "At four.", at: place) }
        #expect(field.all == all && field.pastes == 1 && field.deletes == 0 && copied == "At four.")
        #expect(error.localizedDescription.count < 60)
    }

    // MARK: Behind a selection

    @Test(arguments: [true, false]) func leavesWhatIsSelected(letsSelect: Bool) async throws {
        field.write("Dear Sam, thank you. Bye.")
        (field.selected, field.letsSelect) = (5..<8, letsSelect)
        try await desk.insert(" and Kim", behindSelection: true)
        #expect(field.all == "Dear Sam and Kim, thank you. Bye." && field.arrows == (letsSelect ? 0 : 1))
        // Without a selection there is nothing to get behind. And a dictation replaces it, as typing does.
        try await desk.insert(" and Mia", behindSelection: true)
        field.selected = 0..<4
        try await desk.insert("Hello")
        #expect(field.all == "Hello Sam and Kim and Mia, thank you. Bye." && field.arrows == (letsSelect ? 0 : 1))
    }

    @Test func writesNothingWhenTheSelectionWouldBeLost() async throws {
        field.write("Dear Sam")
        (field.selected, field.letsSelect, field.takesArrows) = (5..<8, false, false)
        await #expect(throws: DeskError.stillSelected) { try await desk.insert(" and Kim", behindSelection: true) }
        #expect(field.all == "Dear Sam" && field.pastes == 0 && copied == " and Kim" && DeskError.stillSelected.localizedDescription.count < 62)
        // It was selected only after the first look.
        field.selected = 8..<8
        field.atLook = (2, { $0.selected = 5..<8 })
        await #expect(throws: DeskError.stillSelected) { try await desk.insert(" and Kim", behindSelection: true) }
        #expect(field.all == "Dear Sam" && field.pastes == 0)
    }

    // MARK: Terminals

    @Test func deletesItInATerminal() async throws {
        (field.tells, field.place.isTerminal) = (false, true)
        field.write("My own words. ")
        try await desk.insert("Größe und Café 👩‍👧 sind da.")
        #expect(await desk.lastText(sincePress: .seconds(9))?.text == "Größe und Café 👩‍👧 sind da.")
        try await desk.replaceLast(with: "Alles da.", sincePress: .seconds(9))
        #expect(field.all == "My own words. Alles da.")
    }

    /// The person has pressed a key since, it has two paragraphs, or a program such as Claude Code would show it in short.
    @Test(arguments: [("One.", Duration.zero), ("One.\nTwo.", .seconds(9)), (String(repeating: "a", count: 801), .seconds(9))])
    func deletesNothingInATerminalWhenItIsNotSure(text: String, sincePress: Duration) async throws {
        (field.tells, field.place.isTerminal) = (false, true)
        try await desk.insert(text)
        await #expect(throws: DeskError.lastNotFound) { try await desk.replaceLast(with: "Two.", sincePress: sincePress) }
        #expect(field.all == text && field.deletes == 0 && copied == "Two.")
    }

    @Test func stopsDeletingWhenThePersonGoesElsewhere() async throws {
        (field.tells, field.place.isTerminal) = (false, true)
        try await desk.insert(String(repeating: "a", count: 300))
        field.atLook = (3, { $0.place.home = Place.Element(node: AXUIElementCreateApplication(3)) })
        await #expect(throws: DeskError.lastNotFound) { try await desk.replaceLast(with: "Two.", sincePress: .seconds(9)) }
        #expect(field.deletes < 100 && field.pastes == 1 && copied == "Two.")
    }
}
