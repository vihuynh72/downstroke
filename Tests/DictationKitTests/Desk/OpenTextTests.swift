import CoreGraphics
import Testing
@testable import DictationKit

/// A part of a window that a test has made up.
private final class Part: TextNode {
    let role: String, frame: CGRect, children: [Part], written: String
    private(set) weak var parent: Part?

    init(_ role: String, _ frame: CGRect, _ children: [Part], written: String = "") {
        (self.role, self.frame, self.children, self.written) = (role, frame, children, written)
        for child in children { child.parent = self }
    }

    /// One line of text.
    static func line(_ text: String, x: Double = 0, y: Double, width: Double = 300, role: String = "AXStaticText") -> Part {
        Part(role, CGRect(x: x, y: y, width: width, height: 20), [], written: text)
    }

    static func == (a: Part, b: Part) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    func look() -> (role: String, frame: CGRect, children: [Part])? { role == "password" ? nil : (role, frame, children) }
    func text(_ role: String, atMost length: Int) -> String? { written }
    var rowsInView: [Part]? { nil }
}

@Suite struct OpenTextTests {
    private let screen = CGRect(x: 0, y: 0, width: 800, height: 400)

    private func read(_ window: Part, cursor: Part? = nil, isChat: Bool = false, atMost length: Int = 8_000) -> String {
        OpenText.read(window, cursor: cursor, isChat: isChat, atMost: length, until: .now + .seconds(30))
    }

    /// A page of a hundred lines that has been scrolled down, so that lines 40 to 59 can be seen, and a field that may stand in it.
    private func page(field: Part? = nil) -> Part {
        let lines = (0..<100).map { Part.line("line \($0)", y: Double($0 - 40) * 20) }
        let all = Part("AXWebArea", CGRect(x: 0, y: -800, width: 800, height: 2000), (field.map { [$0] } ?? []) + lines)
        return Part("AXWindow", screen, [Part.line("a button", y: 380, role: "AXButton"), Part("AXScrollArea", screen, [all])])
    }

    @Test func readsAWindowFromTheTopToTheBottom() {
        let field = Part.line("", y: 300, role: "AXTextArea"), secret = Part.line("hunter2", y: 320, role: "password")
        let cells = [Part.line("7", y: 200), Part("AXColumn", screen, [Part.line("7", y: 200)])]
        let mail = Part("AXGroup", screen, [Part.line("Ann Lee", y: 100), Part.line("Can you come?", y: 120), Part("AXTable", screen, cells), field, secret])
        let bookmarks = Part("AXToolbar", screen, [Part.line("my bank", y: 0)]), reply = Part("AXButton", screen, [Part.line("Reply", y: 0)])
        let window = Part("AXWindow", screen, [bookmarks, reply, mail, Part.line("Send", y: 380, role: "AXButton")])
        #expect(read(window, cursor: field) == "Reply\nAnn Lee\nCan you come?\n7\nSend")
        #expect(read(window) == read(window, cursor: field))
    }

    @Test func whatIsNearTheCursorIsKept() {
        let field = Part.line("", y: 380, role: "AXTextArea"), lines = (0..<20).map { Part.line("line \($0)", y: Double($0) * 18) }
        #expect(read(Part("AXWindow", screen, lines + [field]), cursor: field, atMost: 24) == "line 17\nline 18\nline 19")
    }

    /// The cursor can stand in a field at the top of a page that has been scrolled away.
    @Test func whatIsInViewCountsMoreThanWhatIsNear() {
        let field = Part.line("Search", y: -820, role: "AXTextField"), text = read(page(field: field), cursor: field, atMost: 200)
        #expect(text.contains("Search\nline 0\n") && text.contains("line 40\n") && text.contains("line 59") && !text.contains("line 20\n"))
    }

    @Test func withoutACursorItGoesOnWhereTheViewEnds() {
        // Room for the button and 31 lines, 20 of them in view.
        let text = read(page(), atMost: 9 + 31 * 8)
        #expect(text == (["a button"] + (40...70).map { "line \($0)" }).joined(separator: "\n"))
    }

    /// Somebody can go to another window of the app right after they have talked, and then the cursor is there.
    @Test func aCursorInAnotherWindowDoesNotCount() {
        let field = Part.line("", y: 300, role: "AXTextArea"), other = Part("AXWindow", screen, [Part.line("a secret", y: 280), field]), window = page()
        let app = Part("AXApplication", screen, [window, other])
        #expect(read(window, cursor: field, atMost: 200) == read(window, atMost: 200))
        #expect(OpenText.way(to: field, in: window, until: .now + .seconds(30)) == nil && OpenText.way(to: field, in: app, until: .now + .seconds(30))?.map(\.index) == [1, 1])
    }

    @Test func aSentenceWithALinkStaysOneSentence() {
        let link = Part("AXLink", CGRect(x: 90, y: 0, width: 60, height: 20), [Part.line("the guide", x: 90, y: 0, width: 60)])
        // What follows the link begins behind it and goes on in the next line, so its frame holds both lines.
        let rest = Part("AXStaticText", CGRect(x: 0, y: 0, width: 300, height: 40), [], written: ", it is short.")
        let row = [Part.line("Ann", y: 60, width: 50), Part.line("Hello", x: 100, y: 60, width: 50), Part.line("3:15", x: 700, y: 60, width: 50)]
        #expect(read(Part("AXWindow", screen, [Part.line("Read ", y: 0, width: 88), link, rest] + row)) == "Read the guide, it is short.\nAnn Hello 3:15")
    }

    @Test func aChatSaysWhoWroteWhat() {
        let messages = [Part.line("are you coming?", x: 20, y: 40, width: 200), Part.line("yes", x: 700, y: 80, width: 80),
                        Part.line("bring the drill", x: 20, y: 120, width: 200), Part.line("read at 3:15", x: 690, y: 120, width: 90)]
        let window = Part("AXWindow", screen, [Part("AXGroup", screen, messages)])
        #expect(read(window, isChat: true) == "are you coming?\nMe: yes\nbring the drill read at 3:15")
        #expect(read(window) == "are you coming?\nyes\nbring the drill read at 3:15")
    }
}
