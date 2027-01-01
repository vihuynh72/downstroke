@testable import DictationKit
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1))) final class LearnerTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "learner-\(UUID())")
    private lazy var words = Words(file: home.appending(path: "words.txt"))
    private lazy var learner = Learner(words: words, home: home, step: .milliseconds(1))
    /// What the field holds at one look after the other. The last one stays.
    private var looks: [String?] = [], learned: [String] = []

    deinit { try? FileManager.default.removeItem(at: home) }

    private func watch(_ written: String, _ looks: [String?]) async {
        self.looks = looks
        learner.onName = { self.learned.append($0) }
        learner.watch(written) { self.looks.count > 1 ? self.looks.removeFirst() : self.looks[0] }
        await learner.watching?.value
    }

    @Test func aNamePutRightInItsFieldIsLearnedOnce() async {
        let wrong = "Please open para dev and run it", right = "Please open Paradev and run it"
        // While it is typed, and after it was sent, something else stands there.
        await watch(wrong, [wrong, wrong, "Please open P and run it", "Please open Parad and run it", right, right, right, "Message Claude", "Message Claude", ""])
        #expect(learned == ["Paradev"] && words.all == learned)
    }

    @Test func whatWasOnlyHalfTypedIsNotLearned() async {
        await watch("Please open para dev and run it", ["Please open Parad and run it", ""])
        #expect(words.all.isEmpty)
    }

    @Test func aTerminalSaysNothingButWhatWasSentFromItDoes() async throws {
        let claude = home.appending(path: ".claude"), now = Date.now.timeIntervalSince1970 + 60
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        // One from before, a broken line, one about something else, and the one that counts.
        try """
            {"display":"Please open Paradox and run it","timestamp":\((now - 7200) * 1000)}
            {"display":"Plea
            {"display":"What is the weather like today?","timestamp":\(now * 1000)}
            {"display":"Please open Paradev and run it","timestamp":\(now * 1000),"pastedContents":{}}

            """.write(to: claude.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        await watch("Please open para dev and run it", [nil])
        #expect(words.all == ["Paradev"])
    }

    @Test func codexKeepsSecondsAndNotMilliseconds() throws {
        let codex = home.appending(path: ".codex")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        try #"{"session_id":"a","ts":1000,"text":"old"}\#n{"session_id":"a","ts":2000,"text":"new"}"#.write(to: codex.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        #expect(SentPrompts.since(Date(timeIntervalSince1970: 1500), home: home) == ["new"])
    }

    @Test func anOlderTextCorrectedByHandTeachesToo() async {
        await learner.learn(from: "Ask cog knee about it", to: "Ask Cognee about it")
        #expect(words.all == ["Cognee"])
    }
}
