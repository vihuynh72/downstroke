import AppKit
import Carbon.HIToolbox
import DictationKit
import SwiftUI
import Testing
@testable import OpenWhisper

/// The window and what it draws. Nothing here comes onto the screen.
@MainActor @Suite struct PanelTests {
    @Test func aLineBeginsShortlyBeforeWhatWasFound() {
        let long = "one two three four five six seven eight\nnine ten eleven twelve CAFÉ fourteen"
        #expect(String(RowView.line(of: long, finding: " ").characters) == long.replacingOccurrences(of: "\n", with: " "))
        #expect(String(RowView.line(of: long, finding: "four").characters).hasPrefix("one two three"))
        let line = RowView.line(of: long, finding: "Cafe, fourt.")
        #expect(String(line.characters) == "… eleven twelve CAFÉ fourteen")
        #expect(line.runs.filter { $0.swiftUI.foregroundColor == Ink.ink }.map { String(line[$0.range].characters) } == ["CAFÉ", "fourt"])
    }

    @Test func howLongAgoIsSaidShortly() {
        let now = Date.now
        #expect([20, 90, 3_599, 3_600, 86_399].map { RowView.ago(now - $0, now: now) } == ["now", "1m", "59m", "1h", "23h"])
        #expect(RowView.ago(now - 86_400, now: now) == (now - 86_400).formatted(.dateTime.weekday()))
        #expect(RowView.ago(now - 7 * 86_400, now: now) == (now - 7 * 86_400).formatted(.dateTime.month().day()))
    }

    @Test func whereItWentIsSaidWithoutGaps() {
        var row = Dictation(date: .now - 7_200, seconds: 1, heard: "", text: "", app: "Notes", isScribe: true)
        let ago = row.date.formatted(.relative(presentation: .named))
        #expect(RowView.spoken(row) == "Notes, \(ago), Scribe")
        (row.app, row.isScribe) = ("", false)
        #expect(RowView.spoken(row) == ago)
    }

    @Test func itHangsUnderTheSignAndIsWholeOnTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 949), size = PanelView.size
        func place(_ x: Double?) -> NSRect { Panel.place(under: x.map { NSRect(x: $0, y: 949, width: 34, height: 33) }, on: screen) }
        #expect(place(900) == NSRect(x: 917 - size.width / 2, y: 943 - size.height, width: size.width, height: size.height))
        #expect(place(1470).maxX == 1504 && place(10).minX == 8)
        // In a full menu bar it is somewhere outside.
        #expect(place(nil).maxX == 1504 && place(-4_000) == place(nil))
    }

    @Test func theKeysOfThePanel() throws {
        func key(_ code: Int, _ flags: NSEvent.ModifierFlags = [], _ letter: String = "") throws -> PanelModel.Key? {
            Panel.key(of: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                                        characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: UInt16(code))))
        }
        #expect(try key(kVK_DownArrow, [.numericPad, .function]) == .down && key(kVK_Return) == .take && key(kVK_Escape) == .leave)
        #expect(try key(kVK_Space) == .open && key(kVK_Delete, .command) == .delete && key(kVK_ANSI_P, .command, "p") == .play && key(kVK_ANSI_E, .command, "e") == .correct && key(kVK_ANSI_Z, .command, "z") == .undo && key(kVK_ANSI_Comma, .command, ",") == .settings && key(kVK_ANSI_O, .command, "o") == .file)
        #expect(try key(kVK_LeftArrow) == nil && key(kVK_DownArrow, .shift) == nil && key(kVK_Return, .shift) == nil && key(kVK_Delete) == nil)
    }

    @Test func theCursorIsInTheFieldFromTheStart() async throws {
        let archive = Archive(folder: .temporaryDirectory.appending(path: "panel-nothing")), panel = PanelModel(archive: archive, settings: Settings(archive: archive, mac: .empty))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: PanelView.size), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: PanelView(panel: panel))
        for _ in 0..<100 where !(window.firstResponder is NSTextView) {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        let field = try #require(window.firstResponder as? NSTextView)
        field.insertText("film", replacementRange: NSRange(location: 0, length: 0))
        #expect(panel.words == "film")
    }
}
