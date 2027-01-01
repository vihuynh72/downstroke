import AVFoundation
import Testing
@testable import DictationKit

/// A folder of its own for each test, which is removed afterwards.
final class Scratch {
    let folder = URL.temporaryDirectory.appending(path: "archive-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: folder) }
}

func said(_ text: String, at time: Double = 0, id: UUID = UUID()) -> Dictation {
    // December 2026, plus so many seconds.
    Dictation(id: id, date: Date(timeIntervalSinceReferenceDate: 818_000_000 + time), seconds: 2, heard: text, text: text)
}

private let tone = (0..<32_000).map { Float(sin(Double($0) * 2 * .pi * 440 / 16_000)) * 0.5 }

struct ArchiveTests {
    let scratch = Scratch()
    var folder: URL { scratch.folder }
    var month: URL { folder.appending(path: "texts/2026-12.jsonl") }

    @Test func whatWasKeptIsThereAfterARestartTheNewestFirst() async throws {
        var first = said("first\nwith two lines"), second = said("second", at: 60)
        (first.app, first.bundle, first.isScribe) = ("Notes", "com.apple.Notes", true)
        second.heard = "um second"
        let archive = Archive(folder: folder)
        try await archive.keep(second, sound: [])
        try await archive.keep(first, sound: [])
        #expect(await Archive(folder: folder).recent(5) == [second, first])
        #expect(await archive.recent(1) == [second])
    }

    @Test func aCorrectionIsANewLineAndTheLastOneCounts() async throws {
        let dictation = said("ask clock")
        let archive = Archive(folder: folder)
        try await archive.keep(dictation, sound: [])
        try await archive.change(dictation.id, text: "ask Claude")
        try await archive.change(UUID(), text: "nobody")
        #expect(await archive.search("claude", limit: 5).map(\.heard) == ["ask clock"])
        #expect(await Archive(folder: folder).recent(5).map(\.text) == ["ask Claude"])
        #expect(try Data(contentsOf: month).split(separator: 10).count == 2)
    }

    @Test func aLineThatWasCutOffCostsNothingElse() async throws {
        try await Archive(folder: folder).keep(said("before"), sound: [])
        let handle = try FileHandle(forWritingTo: month)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"id":"cut of"#.utf8))
        try handle.close()
        try await Archive(folder: folder).keep(said("after", at: 1), sound: [])
        #expect(await Archive(folder: folder).recent(5).map(\.text) == ["after", "before"])
    }

    @Test func searchingWantsEveryWordAndIgnoresCaseAndAccents() async throws {
        let archive = Archive(folder: folder)
        try await archive.keep(said("The café opens at nine"), sound: [])
        try await archive.keep(said("Nine lives", at: 1), sound: [])
        #expect(await archive.search("NINE cafe", limit: 5).map(\.text) == ["The café opens at nine"])
        #expect(await archive.search("nine", limit: 1).map(\.text) == ["Nine lives"])
        #expect(await archive.search("ten nine", limit: 5).isEmpty)
        // As somebody says it, with the signs that a sentence has.
        #expect(await archive.search("“Nine”, café.", limit: 5).map(\.text) == ["The café opens at nine"])
        #expect(await archive.search("  ", limit: 5).count == 2)
    }

    @Test func keptSoundCanBeReadAgainAndIsAsLong() async throws {
        let dictation = said("a tone")
        let archive = Archive(folder: folder)
        try await archive.keep(dictation, sound: tone)
        let url = try #require(await archive.sound(of: dictation.id))
        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.channelCount == 1 && file.fileFormat.sampleRate == 16_000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 40_000))
        try file.read(into: buffer)
        #expect(abs(Int(buffer.frameLength) - tone.count) <= 160, "read \(buffer.frameLength)")
        // Two seconds at about 32 kbit/s, and a little around it.
        #expect(try Data(contentsOf: url).count < 20_000)
    }

    @Test func aDeletedOneIsGoneFromTheDiskTooAndTheOthersStay() async throws {
        let gone = said("secret words"), stays = said("other words", at: 1)
        let archive = Archive(folder: folder)
        try await archive.keep(gone, sound: tone)
        try await archive.keep(stays, sound: [])
        try await archive.change(gone.id, text: "secret words again")
        // Deleted at once, while its sound may still be on the way to the disk.
        try await archive.delete(gone.id)
        await archive.finish()
        #expect(await archive.recent(5) == [stays])
        #expect(await Archive(folder: folder).recent(5) == [stays])
        #expect(try !String(contentsOf: month, encoding: .utf8).contains("secret"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "sounds/2026-12").path).isEmpty)
    }

    /// The title of a window was kept once, also that of a private one.
    @Test func whatIsNotKeptAnyMoreGoesWhenTheFileIsWrittenAnew() async throws {
        let stays = said("stays"), goes = said("goes", at: 1)
        let lines = try [stays, goes].map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self).dropLast() + #","window":"My bank"}"# + "\n" }
        try FileManager.default.createDirectory(at: month.deletingLastPathComponent(), withIntermediateDirectories: true)
        try lines.joined().write(to: month, atomically: true, encoding: .utf8)
        let archive = Archive(folder: folder)
        #expect(await archive.recent(5) == [goes, stays])
        try await archive.delete(goes.id)
        #expect(try !String(contentsOf: month, encoding: .utf8).contains("bank"))
        #expect(await Archive(folder: folder).recent(5) == [stays])
    }

    @Test func deletingAllLeavesWhatElseIsInTheFolder() async throws {
        let archive = Archive(folder: folder)
        try await archive.keep(said("one"), sound: tone)
        try Data().write(to: folder.appending(path: "words.txt"))
        try await archive.deleteAll()
        #expect(await archive.recent(5).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["words.txt"])
        try await archive.keep(said("two"), sound: [])
        #expect(await Archive(folder: folder).recent(5).map(\.text) == ["two"])
    }

    @Test func onlyThisUserCanOpenTheFolder() async throws {
        try await Archive(folder: folder).keep(said("mine"), sound: [])
        let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @Test func twentyThousandAreSearchedAtOnce() async throws {
        let words = (0..<80).map { "word\($0)" }.joined(separator: " ")
        let lines = try (0..<20_000).map { try JSONEncoder().encode(said("\(words) number\($0)", at: Double($0))) + [10] }
        try FileManager.default.createDirectory(at: month.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(lines.joined()).write(to: month)
        let archive = Archive(folder: folder)
        #expect(await archive.recent(1).count == 1)
        /// Whether it finds that many, within a time. That one counts only on the machine that runs CI, which has nothing else to do.
        func finds(_ count: Int, within limit: Duration, _ look: () async -> Int) async -> Bool {
            let start = ContinuousClock.now
            return await look() == count && (.now - start < limit || ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == nil)
        }
        for (words, count) in [("word3 word79", 20), ("number0", 1), ("nowhere", 0)] {
            #expect(await finds(count, within: .milliseconds(250)) { await archive.search(words, limit: 20).count })
        }
        #expect(await finds(50, within: .milliseconds(50)) { await archive.recent(50).count })
    }
}
