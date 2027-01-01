import AppKit
import DictationKit
import Testing
@testable import Downstroke

@MainActor @Suite final class PanelModelTests {
    private let folder = URL.temporaryDirectory.appending(path: "panel-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard(name: .init("panel-\(UUID())"))
    private lazy var archive = Archive(folder: folder)
    private var mac = Settings.Mac.empty
    private lazy var panel = PanelModel(archive: archive, settings: Settings(archive: archive, folder: folder, defaults: Memory(), mac: mac), pasteboard: pasteboard)
    private var heard: [String] = []

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    /// The open panel with these texts. The last one is the newest.
    private func open(_ texts: [String]) async throws {
        let month = folder.appending(path: "texts/2001-01.jsonl")
        try FileManager.default.createDirectory(at: month.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(texts.enumerated().map { i, text in try JSONEncoder().encode(said(text, at: i)) + [10] }.joined()).write(to: month)
        // A timer or a search can still say something when the test is over.
        panel.announce = { [weak self] in self?.heard.append($0) }
        panel.begin()
        await panel.settle()
    }

    private func said(_ text: String, at time: Int) -> Dictation {
        Dictation(date: Date(timeIntervalSinceReferenceDate: Double(time)), seconds: 1, heard: text, text: text)
    }

    private var texts: [String] { panel.rows?.map(\.text) ?? [] }
    private var chosen: String? { panel.rows?.first { $0.id == panel.choice.id }?.text }

    @Test func theLastTextIsOneKeyAway() async throws {
        try await open(["old", "new\nwith two lines"])
        #expect(texts == ["new\nwith two lines", "old"] && chosen == texts[0])
        _ = panel.press(.take)
        #expect(pasteboard.string(forType: .string) == texts[0])
        #expect(heard == [texts[0], "Copied"])
    }

    @Test func whoeverTypesAndPressesReturnAtOnceGetsTheFirstHit() async throws {
        try await open(["call the bank", "a film", "Bank holiday", "the end"])
        panel.words = "bank"
        _ = panel.press(.take)
        await panel.settle()
        for _ in 0..<1000 where heard.last != "Copied" { await Task.yield() }
        #expect(texts == ["Bank holiday", "call the bank"] && pasteboard.string(forType: .string) == "Bank holiday")
    }

    /// What they say is the newest text, and it has all the words.
    @Test func whoeverSaysWhatTheyLookForDoesNotFindThat() async throws {
        try await open((0..<150).map { "invoice \($0)" } + ["Invoice."])
        panel.words = "Invoice."
        await panel.settle()
        #expect(texts.count == 100 && chosen == "invoice 149")
        // The next hundred still come.
        panel.more()
        await panel.settle()
        #expect(texts.count == 150 && !texts.contains("Invoice."))
    }

    @Test func butItIsThereWhenNothingElseHasTheWord() async throws {
        try await open(["a film", "Invoice."])
        panel.words = "Invoice."
        await panel.settle()
        #expect(texts == ["Invoice."])
    }

    @Test func theNextTimeItBeginsAnew() async throws {
        try await open(["one", "two"])
        panel.words = "one"
        await panel.settle()
        #expect(texts == ["one"])
        panel.begin()
        await panel.settle()
        #expect(panel.words.isEmpty && chosen == "two" && texts.count == 2)
    }

    @Test func theArrowsStopAtBothEnds() async throws {
        try await open((0..<12).map { "text \($0)" })
        for (key, text) in [(PanelModel.Key.up, 11), (.down, 10), (.pageDown, 2), (.pageDown, 0), (.down, 0), (.pageUp, 8), (.pageUp, 11)] {
            let steps = panel.choice.steps
            _ = panel.press(key)
            // It is said aloud and comes into view.
            #expect(chosen == "text \(text)" && heard.last == chosen && panel.choice.steps > steps)
        }
    }

    @Test func aRestingPointerChoosesNothing() async throws {
        try await open(["c", "b", "a"])
        let rows = try #require(panel.rows), place = NSPoint(x: -5_000, y: 7)
        let steps = panel.choice.steps
        panel.point(at: rows[1], from: place)
        #expect(chosen == "b" && panel.choice.steps == steps)
        // The list has moved, and not the pointer.
        panel.point(at: rows[2], from: place)
        #expect(chosen == "b")
        panel.point(at: rows[2], from: NSPoint(x: -5_000, y: 8))
        #expect(chosen == "c")
    }

    @Test func allOfThemCanBeReached() async throws {
        try await open((0..<250).map { "text \($0)" })
        _ = panel.press(.down)
        for count in [100, 200, 250, 250] {
            #expect(texts.count == count && chosen == "text 248")
            panel.more()
            await panel.settle()
        }
    }

    @Test func aTextThatIsDictatedMeanwhileComesIn() async throws {
        try await open(["first"])
        try await archive.keep(said("second", at: 9), sound: [])
        panel.look()
        await panel.settle()
        #expect(texts == ["second", "first"] && chosen == "first")
    }

    @Test func spaceOpensARowButNotWhileSomebodyTypes() async throws {
        try await open(["pull the plug", "pull request"])
        #expect(panel.press(.open) && panel.opened == panel.choice.id)
        #expect(panel.press(.open) && panel.opened == nil)
        panel.words = "pull"
        await panel.settle()
        #expect(!panel.press(.open) && !panel.press(.delete) && panel.opened == nil && panel.bin.id == nil)
        _ = panel.press(.down)
        #expect(panel.press(.open) && panel.opened == panel.choice.id && chosen == "pull the plug")
        // The page keys turn the pages of the opened text.
        _ = panel.press(.pageDown)
        #expect(panel.pages == 1 && chosen == "pull the plug")
    }

    @Test func aCorrectionIsKept() async throws {
        try await open(["ask clock", "other"])
        _ = panel.press(.down)
        _ = panel.press(.correct)
        #expect(panel.correction == "ask clock" && panel.opened == panel.choice.id)
        for key in [PanelModel.Key.up, .down, .pageDown, .open, .delete, .undo] { #expect(!panel.press(key), "\(key) belongs to the text") }
        panel.correction = "ask Claude"
        #expect(panel.press(.take) && panel.correction == nil && panel.opened != nil && texts == ["other", "ask Claude"])
        #expect(try await saved() == ["other", "ask Claude"])
    }

    @Test(arguments: [("something else", PanelModel.Key.leave), (" \n", .take), ("a text", .take)])
    func withEscapeOrWithoutWordsNothingIsCorrected(text: String, key: PanelModel.Key) async throws {
        try await open(["a text"])
        _ = panel.press(.correct)
        panel.correction = text
        #expect(panel.press(key) && panel.correction == nil && panel.writing == nil && texts == ["a text"])
    }

    @Test func aCorrectionThatWasBegunIsNotLost() async throws {
        try await open(["two", "one"])
        let rows = try #require(panel.rows)
        var learned: [String] = []
        panel.onCorrection = { learned.append("\($0) -> \($1)") }
        panel.correct(rows[0])
        panel.correction = "one, corrected"
        panel.copy(rows[1])
        #expect(pasteboard.string(forType: .string) == "two")
        panel.correct(rows[1])
        panel.correction = "two, corrected"
        panel.words = "two"
        await panel.settle()
        #expect(panel.correction == nil && texts == ["two, corrected"])
        #expect(try await saved() == ["one, corrected", "two, corrected"])
        #expect(learned == ["one -> one, corrected", "two -> two, corrected"])
    }

    @Test func aDeletedRowCanComeBack() async throws {
        try await open(["c", "b", "a"])
        _ = panel.press(.down)
        _ = panel.press(.delete)
        #expect(panel.bin.id == panel.rows?[1].id && chosen == "c")
        // The keys pass over it.
        _ = panel.press(.up)
        #expect(chosen == "a")
        #expect(panel.press(.undo) && panel.bin.id == nil && chosen == "b" && !panel.press(.undo))
        panel.end()
        #expect(try await saved() == ["a", "b", "c"])
    }

    @Test func itIsGoneWithTheNextOneOrWhenThePanelCloses() async throws {
        try await open(["c", "b", "a"])
        _ = panel.press(.delete)
        _ = panel.press(.delete)
        #expect(texts == ["b", "c"] && chosen == "c")
        #expect(try await saved() == ["b", "c"])
        panel.end()
        #expect(try await saved() == ["c"])
    }

    /// Nobody wants to lose ten texts because a key was pressed for too long.
    @Test func aHeldKeyDeletesOnlyOne() async throws {
        try await open(["c", "b", "a"])
        #expect(panel.press(.delete))
        for _ in 0..<5 { #expect(panel.press(.delete, isHeld: true)) }
        #expect(texts == ["a", "b", "c"] && panel.bin.id == panel.rows?[0].id && chosen == "b")
        // It goes on through the rows, and a space in a search is repeated as in any text.
        _ = panel.press(.down, isHeld: true)
        #expect(chosen == "c")
        panel.words = "b"
        #expect(!panel.press(.open, isHeld: true))
        for (key, isHeld) in [(PanelModel.Key.settings, false), (.open, false), (.open, true), (.take, true)] { _ = panel.press(key, isHeld: isHeld) }
        #expect(panel.settings.lines[0].end == .isOn(false))
    }

    @Test func theOnlyOneCanBeDeletedToo() async throws {
        try await open(["a"])
        _ = panel.press(.delete)
        #expect(panel.choice.id == nil)
        _ = panel.press(.take)
        #expect(pasteboard.string(forType: .string) == nil)
        _ = panel.press(.undo)
        #expect(chosen == "a")
    }

    @Test func nothingIsOnItsWayAnyMoreWhenTheAppQuits() async throws {
        try await open(["stays", "goes"])
        _ = panel.press(.delete)
        panel.finish()
        #expect(try String(contentsOf: folder.appending(path: "texts/2001-01.jsonl"), encoding: .utf8).contains("goes") == false)
    }

    @Test func whatCouldNotBeWrittenIsSaidAndIsNotShownAsDone() async throws {
        try await open(["a"])
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: folder.appending(path: "texts/2001-01.jsonl").path)
        _ = panel.press(.correct)
        panel.correction = "b"
        _ = panel.press(.take)
        await panel.writing?.value
        await panel.settle()
        #expect(texts == ["a"] && panel.trouble?.hasPrefix("The correction was not saved: ") == true && heard.contains(panel.trouble ?? "-"))
        panel.end()
        #expect(panel.trouble == nil)
    }

    @Test func anOpenedRowBringsItsSound() async throws {
        try await open(["silent"])
        // Half a second of it, a pause, and half a second more quietly. Nothing is played.
        let tone = (0..<8_000).map { Float(sin(Double($0) / 6)) * 0.5 }
        try await archive.keep(said("spoken", at: 9), sound: tone + [Float](repeating: 0, count: 8_000) + tone.map { $0 / 2 })
        panel.begin()
        await panel.settle()
        _ = panel.press(.open)
        await panel.opening?.value
        let sound = try #require(panel.sound)
        #expect(abs(sound.seconds - 1.5) < 0.05 && !sound.isPlaying && sound.way == 0)
        let url = try #require(await archive.sound(of: panel.choice.id!)), strokes = Sound.strokes(of: url)
        #expect(strokes.count == Sound.pieces && strokes[2...9].allSatisfy { $0! > 0.9 } && strokes[14...21].allSatisfy { $0 == nil })
        #expect(strokes[26...33].allSatisfy { abs($0! - 0.5) < 0.1 })
        _ = panel.press(.open)
        #expect(panel.sound == nil && panel.opened == nil)
    }

    @Test func aTextWithoutSoundSaysSo() async throws {
        try await open(["silent"])
        _ = panel.press(.play)
        await panel.opening?.value
        // It stays open, whether it was before or not.
        #expect(panel.opened == panel.choice.id && panel.trouble == "There is no sound of this one" && heard.last == panel.trouble)
        _ = panel.press(.play)
        #expect(panel.opened == panel.choice.id)
    }

    @Test func theSettingsTakeTheKeysWhileTheyAreOpen() async throws {
        var hasLeft = false
        try await open(["b", "a"])
        panel.onLeave = { hasLeft = true }
        for key in [PanelModel.Key.open, .settings, .down, .down, .down] { _ = panel.press(key) }
        #expect(panel.settings.page == .all && panel.settings.choice.id == 3 && chosen == "a" && panel.opened == nil)
        #expect(heard.last == "Microphone, Automatic")
        // Escape goes back first, and then away.
        _ = panel.press(.leave)
        #expect(panel.settings.page == nil && !hasLeft)
        _ = panel.press(.leave)
        #expect(hasLeft)
        _ = panel.press(.settings)
        panel.end()
        #expect(panel.settings.page == nil)
    }

    @Test func anEmptyPanelBeginsWithWhatWasDictatedElsewhere() async throws {
        mac.willow = folder.appending(path: "willow")
        let transcripts = mac.willow.appending(path: "Transcripts")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try Data(#"{"text":"from before","date":800000000}"#.utf8).write(to: transcripts.appending(path: "\(UUID()).json"))
        try await open([])
        #expect(panel.hasNothing)
        _ = panel.press(.take)
        await panel.settings.work?.value
        await panel.settle()
        #expect(texts == ["from before"] && chosen == "from before" && pasteboard.string(forType: .string) == nil)
    }

    /// What another start of the app would find.
    private func saved() async throws -> [String] {
        await panel.writing?.value
        return await Archive(folder: folder).recent(9).map(\.text)
    }
}
