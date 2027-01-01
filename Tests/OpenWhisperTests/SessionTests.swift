import DictationKit
import Foundation
import Testing
import os
@testable import OpenWhisper

/// A microphone that hears a quiet room at once, or does not open.
private final class Room: SoundSource {
    let onAudio: @Sendable ([Float], Double) -> Void, onFailure: @Sendable (String) -> Void
    let isBroken: Bool

    init(_ onAudio: @escaping @Sendable ([Float], Double) -> Void, _ onFailure: @escaping @Sendable (String) -> Void, isBroken: Bool) {
        (self.onAudio, self.onFailure, self.isBroken) = (onAudio, onFailure, isBroken)
    }

    func start() {
        if isBroken { onFailure("No microphone is there") } else { onAudio((0..<8000).map { _ in Float.random(in: -0.0005...0.0005) }, 16_000) }
    }

    func stop() {}
}

/// Understands one sentence after the other, and an empty list of them not at all.
private actor Reader: Hearing {
    private var texts: [String]
    init(_ texts: [String]) { self.texts = texts }
    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {}
    func read(_ sound: [Float]) async throws -> String {
        guard !texts.isEmpty else { throw CocoaError(.fileReadUnknown) }
        return texts.removeFirst()
    }
    func rest() async {}
}

@MainActor @Suite(.timeLimit(.minutes(1))) final class SessionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID())")
    private var shown: [BarModel.State] = [], written: [String] = [], ended: [KeySign] = [], muted = false
    private let rooms = OSAllocatedUnfairLock<[Room]>(initialState: [])
    /// What happens when a text is written.
    private var write: (String) async throws -> Void = { _ in }
    private lazy var archive = Archive(folder: folder)

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func session(_ texts: [String], isBroken: Bool = false, tidied: @escaping (String) -> String = { $0 }) -> Session {
        var hearing = Listener.Parts()
        hearing.ears = Reader(texts)
        hearing.mayListen = { true }
        hearing.source = { [rooms] onAudio, onFailure in
            let room = Room(onAudio, onFailure, isBroken: isBroken)
            rooms.withLock { $0.append(room) }
            return room
        }
        let hush = Hush(speakers: .init(current: { 1 }, isMuted: { _ in self.muted }, mute: { self.muted = $1 }),
                        defaults: UserDefaults(suiteName: "session-\(UUID())")!)
        let session = Session(parts: .init(
            listener: Listener(parts: hearing), archive: archive, hush: hush, show: { self.shown.append($0) },
            place: { Place(app: "Notes", bundle: "com.apple.Notes", window: "Ideas") },
            tidied: { text, _ in tidied(text) },
            write: { text, _ in
                self.written.append(text)
                try await self.write(text)
            }))
        session.end = { [weak session] sign in
            self.ended.append(sign)
            session?.take(sign)
        }
        return session
    }

    private func soon(_ isSo: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await isSo() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Holds the key until the microphone is open.
    private func hold(_ session: Session) async {
        let before = rooms.withLock { $0.count }
        session.take(.begin(.dictate))
        _ = await soon { rooms.withLock { $0.count } > before }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func whatIsSaidWhileTheKeyIsDownStandsAtTheCursor() async {
        let session = session(["hello there"])
        await hold(session)
        #expect(shown.last == .listening(isScribe: false) && muted)
        session.take(.finish)
        #expect(shown.last == .working(isScribe: false))
        #expect(await soon { shown.last == .hidden })
        #expect(written == ["hello there"] && !muted)
        #expect(await archive.recent(9).map { "\($0.text), \($0.app), \($0.window)" } == ["hello there, Notes, Ideas"])
    }

    @Test func itIsKeptBeforeItIsWritten() async {
        let session = session(["hello"])
        var kept = 0
        write = { _ in kept = await self.archive.recent(9).count }
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.last == .hidden } && kept == 1)
    }

    @Test func theHistoryHasWhatWasHeardAndWhatWasWritten() async {
        let session = session(["um hello"]) { $0.replacing("um ", with: "") }
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.last == .hidden })
        #expect(written == ["hello"])
        #expect(await archive.recent(1).map { [$0.heard, $0.text] } == [["um hello", "hello"]])
    }

    @Test func twoQuickOnesAreBothWrittenInTheirOrder() async {
        let session = session(["one", "two"])
        write = { if $0 == "one" { try await Task.sleep(for: .milliseconds(200)) } }
        await hold(session)
        session.take(.finish)
        await hold(session)
        #expect(shown.last == .listening(isScribe: false) && muted)
        session.take(.finish)
        #expect(await soon { written.count == 2 && shown.last == .hidden })
        #expect(written == ["one", "two"] && !muted)
    }

    @Test func escapeThrowsItAway() async {
        let session = session(["one"])
        await hold(session)
        session.take(.cancel)
        #expect(shown.last == .hidden)
        #expect(await soon { !muted })
        #expect(await archive.recent(9).isEmpty && written.isEmpty)
    }

    @Test func aLongOneThatWasThrownAwayIsInTheHistory() async {
        let session = session(["a long story"])
        session.shortest = 0
        await hold(session)
        session.take(.cancel)
        #expect(await soon { await archive.recent(9).map(\.text) == ["a long story"] })
        #expect(written.isEmpty && !muted)
    }

    @Test func escapeStopsATextThatIsNotWrittenYet() async {
        let session = session(["one", "two"])
        write = { _ in try await Task.sleep(for: .milliseconds(200)) }
        await hold(session)
        session.take(.finish)
        await hold(session)
        session.take(.finish)
        #expect(await soon { written == ["one"] })
        session.take(.cancel)
        #expect(await soon { await archive.recent(9).count == 2 })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(written == ["one"] && shown.last == .hidden)
    }

    @Test func whenNothingTakesTheTextTheBarSaysSo() async {
        struct Nowhere: LocalizedError { let errorDescription: String? = "No text field there" }
        let session = session(["hello"])
        session.patience = .milliseconds(50)
        write = { _ in throw Nowhere() }
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.contains(.notice("No text field there", sign: "doc.on.clipboard")) })
        #expect(await soon { shown.last == .hidden })
    }

    @Test func aMicrophoneThatDoesNotOpenEndsItWithALine() async {
        let session = session([], isBroken: true)
        session.patience = .milliseconds(50)
        session.take(.begin(.dictate))
        #expect(await soon { ended == [.cancel] && shown.contains(.notice("No microphone is there", sign: "mic.slash")) })
        #expect(await soon { shown.last == .hidden && !muted })
    }

    @Test func aMicrophoneThatGoesAwayLeavesWhatWasHeard() async {
        let session = session(["half a sentence"])
        session.patience = .milliseconds(50)
        await hold(session)
        rooms.withLock { $0.last }?.onFailure("The microphone went away")
        #expect(await soon { written == ["half a sentence"] })
        #expect(ended == [.finish] && shown.contains { if case .notice("The microphone went away", _, _) = $0 { true } else { false } })
    }

    @Test func aQuietRoomWritesNothing() async {
        let session = session([""])
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.last == .hidden })
        #expect(await archive.recent(9).isEmpty && written.isEmpty)
    }

    @Test func soundThatCannotBeReadIsKept() async throws {
        let session = session([])
        (session.shortest, session.patience) = (0, .milliseconds(50))
        await hold(session)
        session.take(.finish)
        #expect(await soon { await archive.recent(9).count == 1 })
        let kept = try #require(await archive.recent(1).first)
        #expect(await archive.sound(of: kept.id) != nil && written.isEmpty)
    }

    @Test func theBarSaysWhetherTheHandsAreFreeAndWhoWrites() async {
        let session = session(["x"])
        await hold(session)
        session.take(.lock)
        if case .listening(false, .some) = shown.last {} else { Issue.record("No time in the bar") }
        session.take(.change(.scribe))
        if case .listening(true, .some) = shown.last {} else { Issue.record("No pencil in the bar") }
        session.take(.cancel)
    }
}
