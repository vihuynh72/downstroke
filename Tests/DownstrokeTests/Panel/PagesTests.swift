import Foundation
import Testing
@testable import DictationKit
@testable import Downstroke

@MainActor @Suite final class PagesTests {
    private let folder = URL.temporaryDirectory.appending(path: "pages-\(UUID().uuidString)")
    private var ours: URL { folder.appending(path: "ours") }
    private var clearDive: URL { folder.appending(path: "Clear Dive") }
    private var trouble: [String] = [], shown: [URL] = []
    private lazy var settings = {
        var mac = Settings.Mac.empty
        mac.clearDive = clearDive
        mac.show = { [weak self] in self?.shown.append($0) }
        let settings = Settings(archive: Archive(folder: ours), folder: ours, defaults: Memory(), mac: mac)
        settings.onTrouble = { [weak self] in self?.trouble.append($0) }
        return settings
    }()
    private var pages: Pages { settings.pages }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func write(_ text: String, to path: String, in folder: URL? = nil) throws -> URL {
        let file = (folder ?? ours).appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private func read(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }

    @Test func aPageIsKeptWhenSomebodyLeavesIt() throws {
        let chat = try write("Short.\n", to: "style/chat.md"), mail = try write("Hi Sam,\n", to: "style/mail.md")
        settings.go(to: .pages)
        #expect(settings.lines.map(\.name) == ["Chats", "Emails", "Prompts for AI tools", "Everything else", "Facts about you"])
        #expect(settings.press(.take) && settings.title == "How you write in chats" && pages.text == "Short.\n")
        // All keys but two belong to the text.
        for key in [PanelModel.Key.take, .open, .up, .pageDown, .delete, .undo, .play, .correct] { #expect(!settings.press(key), "\(key)") }
        pages.text = "Short. No greeting.\n"
        #expect(try read(chat) == "Short.\n")
        #expect(settings.press(.leave) && settings.page == .pages && settings.choice.id == 0)
        #expect(try read(chat) == "Short. No greeting.\n")
        // And when the panel closes in the middle of it.
        settings.go(to: .page(1))
        pages.text = "Hello Sam,\n"
        settings.end()
        #expect(try read(mail) == "Hello Sam,\n" && trouble.isEmpty && pages.number == nil)
    }

    @Test func aPageThatIsMissingIsMadeWithTheFirstWords() throws {
        settings.go(to: .page(3))
        #expect(pages.text.isEmpty && trouble.isEmpty)
        settings.back()
        #expect(!FileManager.default.fileExists(atPath: ours.path))
        settings.go(to: .page(3))
        pages.text = "Plain words."
        settings.back()
        #expect(try read(ours.appending(path: "style/other.md")) == "Plain words.")
    }

    @Test func thePageOfClearDiveCountsUntilThereIsOneOfOurOwn() throws {
        let theirs = try write("Name: Sam\n", to: "about me.txt", in: clearDive)
        settings.go(to: .page(4))
        #expect(pages.file == theirs && pages.text == "Name: Sam\n" && pages.note.contains("Clear Dive"))
        let own = try write("Name: Sam Lee\n", to: "about me.txt")
        settings.go(to: .page(4))
        #expect(pages.file == own && pages.text == "Name: Sam Lee\n" && !pages.note.contains("Clear Dive"))
    }

    @Test func whatAnotherAppWroteMeanwhileStaysBesideIt() throws {
        let facts = try write("Name: Sam\n", to: "about me.txt")
        settings.go(to: .page(4))
        pages.text = "Name: Sam Lee\n"
        _ = try write("Name: Sam\nSchool: here\n", to: "about me.txt")
        settings.back()
        #expect(try read(facts) == "Name: Sam Lee\n")
        #expect(try read(ours.appending(path: "about me.other.txt")) == "Name: Sam\nSchool: here\n")
        #expect(trouble == ["Another app changed it too. That is in “about me.other.txt”"])
    }

    @Test func whatTheDiskDoesNotTakeStaysOnThePage() throws {
        // A file stands where the folder belongs.
        let inTheWay = try write("", to: "style")
        settings.go(to: .page(0))
        pages.text = "Short."
        settings.end()
        #expect(trouble.count == 1 && settings.page == .page(0) && pages.text == "Short.")
        try FileManager.default.removeItem(at: inTheWay)
        settings.end()
        #expect(try trouble.count == 1 && settings.page == nil && read(ours.appending(path: "style/chat.md")) == "Short.")
    }

    @Test func aPageThatCannotBeReadIsNotWrittenOver() throws {
        let chat = try write("", to: "style/chat.md"), odd = Data([0xFF, 0xFE, 0x41])
        try odd.write(to: chat)
        settings.go(to: .page(0))
        #expect(trouble == ["This page cannot be read"] && !pages.canWrite)
        pages.text = "New"
        settings.back()
        #expect(try Data(contentsOf: chat) == odd)
    }

    @Test func theEditorGetsWhatWasWrittenSoFar() throws {
        let chat = try write("Short.", to: "style/chat.md")
        settings.go(to: .page(0))
        pages.text = "Short!"
        #expect(settings.press(.file) && shown == [chat])
        #expect(try read(chat) == "Short!")
    }
}
