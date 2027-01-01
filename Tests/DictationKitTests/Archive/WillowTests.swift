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
            {"id":"\(first)","text":"ask clock","afterEdit":"ask Claude","beforeEdit":"ask clock","status":"completed",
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
        try write("odd.json", #"{"text":"an odd name","appContext":{},"date":818000120}"#)
        try write("notes.txt", "not a transcript")
        let before = try contents()

        let archive = Archive(folder: folder), seen = Mutex<[[Int]]>([])
        #expect(try await archive.bringAlong(from: willow) { done, total in seen.withLock { $0.append([done, total]) } } == 3)
        #expect(seen.withLock { $0 } == (1...6).map { [$0, 6] })

        let all = await archive.recent(9)
        #expect(all.map(\.text) == ["an odd name", "second", "ask Claude"])
        #expect(all.last == Dictation(id: first, date: Date(timeIntervalSinceReferenceDate: 818_000_000), seconds: 3.5,
                                      heard: "ask clock", text: "ask Claude", app: "Notes", bundle: "com.apple.Notes", window: "A note"))
        for (id, sound) in [(first, "one"), (second, "two")] {
            let url = try #require(await archive.sound(of: id))
            #expect(try String(contentsOf: url, encoding: .utf8) == sound)
        }

        #expect(try await Archive(folder: folder).bringAlong(from: willow) == 0)
        #expect(await Archive(folder: folder).recent(9) == all)
        #expect(try contents() == before)
    }

    @Test func aFolderThatIsNotThereIsAnError() async {
        await #expect(throws: (any Error).self) { try await Archive(folder: folder).bringAlong(from: willow) }
    }
}
