import Foundation
import Testing
@testable import DictationKit

@Suite(.timeLimit(.minutes(1))) final class DraftTests {
    private let folder = URL.temporaryDirectory.appending(path: "drafts-\(UUID().uuidString)")
    private var files: [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Waits for something that happens in the background, and no longer than a few seconds.
    private func soon(_ isTrue: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if isTrue() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    private func size(of file: URL?) -> Int { file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } ?? 0 }

    private func sound(_ seconds: Double) -> [Float] { (0..<Int(seconds * 16_000)).map { Float($0) / 100_000 } }

    /// Writes as an app does, and leaves the file as it is when the app is killed: without its lock, and cut off anywhere.
    private func leave(_ seconds: Double, cutOff bytes: Int = 0) async throws {
        let draft = Draft(in: folder)
        draft.add(sound(seconds))
        #expect(await soon { size(of: files.first) == Int(seconds * 64_000) })
        let file = try #require(files.first), data = try Data(contentsOf: file)
        draft.discard()
        #expect(await soon { files.isEmpty })
        try data.dropLast(bytes).write(to: file)
    }

    @Test func isOnTheDiskOnceASecondAndForNobodyElse() async throws {
        let draft = Draft(in: folder)
        for _ in 0..<19 { draft.add(sound(0.1)) }
        #expect(await soon { size(of: files.first) == 64_000 })
        #expect(try FileManager.default.attributesOfItem(atPath: files[0].path)[.posixPermissions] as? Int == 0o600)
        draft.flush()
        #expect(await soon { size(of: files.first) == 19 * 6400 })
        // It is still being said.
        #expect(Draft.leftBehind(in: folder).isEmpty)
        draft.discard()
        draft.add(sound(2))
        draft.flush()
        try await Task.sleep(for: .milliseconds(50))
        #expect(files.isEmpty)
    }

    @Test func whatWasLeftBehindIsThereUpToItsLastWholeSample() async throws {
        let before = Date.now
        try await leave(1.5, cutOff: 3)
        let left = Draft.leftBehind(in: folder)
        #expect(left.count == 1 && left[0].isNew && left[0].sound == sound(1.5).dropLast())
        #expect(abs(left[0].draft.start.timeIntervalSince(before)) < 1)
        left[0].draft.discard()
        #expect(await soon { files.isEmpty })
    }

    /// If the app ends over it once more, the next start has to know.
    @Test func whatWasTakenBeforeIsNotNewAnyMore() async throws {
        try await leave(1)
        #expect(Draft.leftBehind(in: folder).map(\.isNew) == [true])
        #expect(Draft.leftBehind(in: folder).map(\.isNew) == [false])
    }

    @Test func aFolderThatCannotBeWrittenIsNoTrouble() async {
        let draft = Draft(in: URL(filePath: "/dev/null/drafts"))
        draft.add(sound(3))
        draft.flush()
        draft.discard()
        #expect(Draft.leftBehind(in: URL(filePath: "/dev/null/drafts")).isEmpty)
    }
}
