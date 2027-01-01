import Foundation
import Synchronization
import Testing
@testable import DictationKit

struct WillowTests {
    let scratch = Scratch()
    var willow: URL { scratch.folder.appending(path: "willow") }
    var folder: URL { scratch.folder.appending(path: "ours") }

    private func write(_ name: String, _ json: String, in place: String = "Transcripts") throws {
        let url = willow.appending(path: "\(place)/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
    }

    /// Every file under Willow's folder with what is in it.
    private func contents() throws -> [String: Data] {
        let names = try FileManager.default.subpathsOfDirectory(atPath: willow.path)
        return Dictionary(uniqueKeysWithValues: names.map { ($0, (try? Data(contentsOf: willow.appending(path: $0))) ?? Data()) })
    }

    @Test func completedOnesComeAlongOnceWithTheCorrectedTextAndTheSound() async throws {
        let first = UUID(), second = UUID(), elsewhere = scratch.folder.appending(path: "willow/Recordings/other.opus")
        try write("\(first).json", """
            {"id":"\(first)","text":"ask clock","afterEdit":"Notes from Monday. ask Claude","beforeEdit":"something else","status":"completed",
             "date":818000000,"recordingDuration":3.5,"audioURL":"\(elsewhere.absoluteString)",
             "appContext":{"application":{"name":"Notes","bundle_id":"com.apple.Notes"},"window":{"title":"A note"}}}
            """)
        // No status, no context, and its sound only lies under the same name.
        try write("\(second).json", #"{"text":"second","date":818000060}"#)
        try write("other.opus", "one", in: "Recordings")
        try write("\(second).opus", "two", in: "Recordings")
        try write("cancelled.json", #"{"text":"no","status":"cancelled","date":818000000}"#)
        try write("empty.json", #"{"text":"","status":"completed","date":818000000}"#)
        try write("broken.json", #"{"text":"cut of"#)
        try write("odd.json", #"{"text":"an odd name","afterEdit":"groceries and more","appContext":{},"date":818000120}"#)
        try write("notes.txt", "not a transcript")
        let before = try contents()

        let archive = Archive(folder: folder), seen = Mutex<[[Int]]>([])
        #expect(try await archive.bringAlong(from: willow) { done, total in seen.withLock { $0.append([done, total]) } } == 3)
        #expect(seen.withLock { $0 } == (1...6).map { [$0, 6] })

        let all = await archive.recent(9)
        #expect(all.map(\.text) == ["an odd name", "second", "ask Claude"])
        #expect(all.last == Dictation(id: first, date: Date(timeIntervalSinceReferenceDate: 818_000_000), seconds: 3.5,
                                      heard: "ask clock", text: "ask Claude", app: "Notes", bundle: "com.apple.Notes"))
        for (id, sound) in [(first, "one"), (second, "two")] {
            let url = try #require(await archive.sound(of: id))
            #expect(try String(contentsOf: url, encoding: .utf8) == sound)
        }

        #expect(try await Archive(folder: folder).bringAlong(from: willow) == 0)
        #expect(await Archive(folder: folder).recent(9) == all)
        #expect(try contents() == before)
    }

    @Test func whatWasDeletedStaysDeletedWhenTheyComeAlongAgain() async throws {
        let gone = UUID(), stays = UUID()
        for (id, text) in [(gone, "gone"), (stays, "stays")] {
            try write("\(id).json", #"{"text":"\#(text)","date":818000000}"#)
            try write("\(id).opus", text, in: "Recordings")
        }
        let archive = Archive(folder: folder)
        #expect(try await archive.bringAlong(from: willow) == 2)
        try await archive.delete(gone)
        for archive in [archive, Archive(folder: folder)] {
            #expect(try await archive.bringAlong(from: willow) == 0)
            #expect(await archive.recent(9).map(\.text) == ["stays"])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "sounds/2026-12").path) == ["\(stays).opus"])
    }

    @Test func aFolderThatIsNotThereIsAnError() async {
        await #expect(throws: (any Error).self) { try await Archive(folder: folder).bringAlong(from: willow) }
    }

    private let said = "please send the notes to clock before the meeting tomorrow"
    private let right = "please send the notes to Claude before the meeting tomorrow."

    @Test func aCorrectedWordIsTakenAloneOrOutOfTheWholeField() {
        #expect(Archive.correction(of: said, in: right) == right)
        #expect(Archive.correction(of: said, in: "Hi Sam,\n\nearlier text. \(right)\nAnd more that was typed.") == right)
        #expect(Archive.correction(of: said, in: "What stood there before. \(right)") == right)
        #expect(Archive.correction(of: "ask clock", in: "ask Claude") == "ask Claude")
        let split = said.replacingOccurrences(of: "meeting", with: "meet up")
        #expect(Archive.correction(of: said, in: split) == split)
    }

    @Test func wordsThatWereNotSaidNeverGetIn() {
        // Nothing in common, and a field from before the dictation was put in.
        #expect(Archive.correction(of: said, in: "a grocery list with eggs and milk") == nil)
        #expect(Archive.correction(of: said, in: "Hi Sam, I hope the week is going well.") == nil)
        // Deleted afterwards, with and without other words standing there.
        #expect(Archive.correction(of: said, in: "please send the notes") == nil)
        #expect(Archive.correction(of: said, in: "please send the notes to Sam and then go home") == nil)
        #expect(Archive.correction(of: "ask clock", in: "please ask Bob today") == nil)
        #expect(Archive.correction(of: "ask clock", in: "ask Claude Thanks") == nil)
        // Typed into the middle of it.
        #expect(Archive.correction(of: said, in: right.replacingOccurrences(of: "notes", with: "notes and slides")) == nil)
        #expect(Archive.correction(of: "send the notes", in: "send the old notes") == nil)
        #expect(Archive.correction(of: "clock", in: "Claude") == nil)
    }
}
