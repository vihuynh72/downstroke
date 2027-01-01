import AppKit
import Foundation
import Testing
@testable import DictationKit
@testable import OpenWhisper

@MainActor @Suite final class NamesTests {
    private let folder = URL.temporaryDirectory.appending(path: "names-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "words.txt") }
    private var shown: [URL] = [], trouble: [String] = []
    /// The settings with the page open.
    private lazy var settings = {
        var mac = Settings.Mac.empty
        mac.show = { [weak self] in self?.shown.append($0) }
        let settings = Settings(archive: Archive(folder: folder), folder: folder, defaults: Memory(), mac: mac)
        settings.onTrouble = { [weak self] in self?.trouble.append($0) }
        return settings
    }()
    private var names: Names { settings.names }
    private var rows: [String] { names.rows.map(\.id) }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func open(_ lines: String...) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try lines.map { $0 + "\n" }.joined().write(to: file, atomically: true, encoding: .utf8)
        settings.go(to: .all)
        settings.go(to: .names)
    }

    private func saved() throws -> [String] { try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init) }

    @Test func theNewestStandsFirstWithWhatItWasMistakenFor() throws {
        try open("Claude: clot, clock?", "Evie Ho", "", "Paradev")
        #expect(rows == ["Paradev", "Evie Ho", "Claude"] && names.choice.id == "Paradev")
        #expect(names.rows[2].misheard == "clot" && names.rows[2].once == "clock" && names.rows[2].spoken == "Claude, misheard as clot, once as clock")
    }

    @Test func aNameIsFoundByItsOwnLettersAndByTheWrongOnes() throws {
        try open("Claude: clot, clock?", "Tuấn Anh", "Clara")
        for (typed, found) in [("cla", ["Clara", "Claude"]), ("CLOCK", ["Claude"]), ("tuan", ["Tuấn Anh"])] {
            names.typed = typed
            // What was typed can be added too, but it is not what Return means first.
            #expect(rows == found + ["+\(typed)"] && names.choice.id == found[0])
        }
        names.typed = "claude"
        #expect(rows == ["Claude"])
    }

    @Test func returnAddsANameThatIsNotThere() throws {
        try open("Claude")
        names.typed = " Evie Ho "
        #expect(rows == ["+Evie Ho"])
        #expect(settings.press(.take))
        #expect(try saved() == ["Claude", "Evie Ho"])
        #expect(names.typed.isEmpty && rows == ["Evie Ho", "Claude"] && names.choice.id == "Evie Ho" && trouble.isEmpty)
        // What could be an order to a model is no name.
        names.typed = "what: is this?"
        #expect(rows.isEmpty && settings.press(.take))
        #expect(try saved() == ["Claude", "Evie Ho"])
    }

    @Test func aNameIsTakenAwayAndCanComeBack() throws {
        try open("Claude: clot", "Paradev", "Veedhi")
        _ = settings.press(.down)
        #expect(settings.press(.delete) && names.bin.id == "Paradev" && names.choice.id == "Claude")
        // A held key does not go on with it, and the arrows pass over it.
        #expect(settings.press(.delete, isHeld: true) && settings.press(.up) && names.choice.id == "Veedhi")
        #expect(settings.press(.undo) && names.bin.id == nil && names.choice.id == "Paradev")
        #expect(try saved().count == 3)
        _ = settings.press(.delete)
        // It is gone when somebody leaves the page.
        #expect(settings.press(.leave) && settings.page == .all && settings.lines[settings.choice.id!].name == "Names")
        #expect(try saved() == ["Claude: clot", "Veedhi"])
    }

    @Test func aNameCanBeWrittenInAnotherWay() throws {
        try open("cognee", "Claude")
        _ = settings.press(.down)
        _ = settings.press(.delete)
        names.typed = "Cognee"
        #expect(rows == ["cognee", "+Cognee"] && names.choice.id == "+Cognee")
        _ = settings.press(.take)
        #expect(try saved() == ["Claude", "Cognee"])
    }

    @Test func whileSomebodyTypesSpaceIsASpace() throws {
        try open("Evie Ho: every ho, eve ho")
        #expect(settings.press(.open) && names.opened == "Evie Ho" && settings.press(.open) && names.opened == nil)
        names.typed = "Evie"
        #expect(!settings.press(.open) && !settings.press(.delete) && !settings.press(.undo) && names.opened == nil && names.bin.id == nil)
        _ = settings.press(.down)
        #expect(settings.press(.open))
    }

    @Test func aListThatCannotBeReadIsNotWrittenOver() throws {
        try open()
        try Data([0xFF, 0xFE, 0x41]).write(to: file)
        settings.go(to: .names)
        names.typed = "Evie Ho"
        #expect(settings.press(.take) && trouble == ["The list of names cannot be changed"] && names.typed == "Evie Ho")
        #expect(try Data(contentsOf: file) == Data([0xFF, 0xFE, 0x41]))
    }

    @Test func theFileItselfCanBeOpened() throws {
        settings.go(to: .names)
        #expect(names.rows.isEmpty && settings.press(.file) && shown == [file])
        #expect(try Data(contentsOf: file).isEmpty)
    }
}
