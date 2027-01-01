import AppKit
import DictationKit
import Testing
@testable import OpenWhisper

@MainActor @Suite final class PanelModelTests {
    private let folder = URL.temporaryDirectory.appending(path: "panel-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private lazy var archive = Archive(folder: folder)
    private lazy var panel = PanelModel(archive: archive, pasteboard: pasteboard)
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
        panel.announce = { [unowned self] in heard.append($0) }
        panel.begin()
        await panel.settle()
    }

    private func said(_ text: String, at time: Int) -> Dictation {
        Dictation(date: Date(timeIntervalSinceReferenceDate: Double(time)), seconds: 1, heard: text, text: text)
    }

    private var texts: [String] { panel.rows?.map(\.text) ?? [] }
    private var chosen: String? { panel.rows?.first { $0.id == panel.chosen }?.text }

    @Test func theLastTextIsOneKeyAway() async throws {
        try await open(["old", "new\nwith two lines"])
        #expect(texts == ["new\nwith two lines", "old"] && chosen == texts[0])
        panel.press(.take)
        #expect(pasteboard.string(forType: .string) == texts[0])
        #expect(heard == [texts[0], "Copied"])
    }

    @Test func whoeverTypesAndPressesReturnAtOnceGetsTheFirstHit() async throws {
        try await open(["call the bank", "a film", "Bank holiday", "the end"])
        panel.words = "bank"
        panel.press(.take)
        await panel.settle()
        for _ in 0..<1000 where heard.last != "Copied" { await Task.yield() }
        #expect(texts == ["Bank holiday", "call the bank"] && pasteboard.string(forType: .string) == "Bank holiday")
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
            let steps = panel.steps
            panel.press(key)
            // It is said aloud and comes into view.
            #expect(chosen == "text \(text)" && heard.last == chosen && panel.steps > steps)
        }
    }

    @Test func aRestingPointerChoosesNothing() async throws {
        try await open(["c", "b", "a"])
        let rows = try #require(panel.rows), place = NSPoint(x: -5_000, y: 7)
        let steps = panel.steps
        panel.point(at: rows[1], from: place)
        #expect(chosen == "b" && panel.steps == steps)
        // The list has moved, and not the pointer.
        panel.point(at: rows[2], from: place)
        #expect(chosen == "b")
        panel.point(at: rows[2], from: NSPoint(x: -5_000, y: 8))
        #expect(chosen == "c")
    }

    @Test func allOfThemCanBeReached() async throws {
        try await open((0..<250).map { "text \($0)" })
        panel.press(.down)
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
}
