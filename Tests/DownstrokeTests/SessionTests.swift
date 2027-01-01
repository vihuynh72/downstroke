import DictationKit
import Foundation
import Testing
import os
@testable import Downstroke

/// A microphone that hears a quiet room at once or once it is told to, or does not open.
private final class Room: SoundSource {
    let onAudio: @Sendable ([Float], Double) -> Void, onFailure: @Sendable (String) -> Void
    let isBroken: Bool, isSlow: Bool

    init(_ onAudio: @escaping @Sendable ([Float], Double) -> Void, _ onFailure: @escaping @Sendable (String) -> Void, isBroken: Bool, isSlow: Bool) {
        (self.onAudio, self.onFailure, self.isBroken, self.isSlow) = (onAudio, onFailure, isBroken, isSlow)
    }

    func start() { if isBroken { onFailure("No microphone is there") } else if !isSlow { hear() } }

    func hear() { onAudio((0..<8000).map { _ in Float.random(in: -0.0005...0.0005) }, 16_000) }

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
    /// Where the cursor is, what Scribe makes of an order, and what has taken the place of the text before it.
    private var place = Place(app: "Notes", bundle: "com.apple.Notes", window: "Ideas"), rewritten: [String] = []
    private var scribe: (String) async throws -> ScribeAnswer = { ScribeAnswer(kind: .write, text: $0) }, seen: [String] = []
    /// What could be heard, and whether the loudspeakers were muted then.
    private var chimes: [String] = []
    private var takesEscape = false, stands: [String] = []

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func session(_ texts: [String], isBroken: Bool = false, isSlow: Bool = false, tidied: @escaping (String) -> String = { $0 }) -> Session {
        var hearing = Listener.Parts()
        hearing.ears = Reader(texts)
        hearing.mayListen = { true }
        hearing.source = { [rooms] onAudio, onFailure in
            let room = Room(onAudio, onFailure, isBroken: isBroken, isSlow: isSlow)
            rooms.withLock { $0.append(room) }
            return room
        }
        let hush = Hush(speakers: .init(current: { 1 }, isMuted: { _ in self.muted }, mute: { self.muted = $1 }, tell: { _ in }),
                        defaults: UserDefaults(suiteName: "session-\(UUID())")!)
        let session = Session(parts: .init(
            listener: Listener(parts: hearing), archive: archive, hush: hush,
            chime: { self.chimes.append(($0 ? "up" : "down") + (self.muted ? ", muted" : "")) }, show: { self.shown.append($0) },
            place: { self.place },
            tidied: { text, _ in tidied(text) },
            fitted: { text, place in if case .text("so", _, _) = place.field { " " + text } else { text } },
            write: { text, _, isBehindSelection in
                self.written.append(text + (isBehindSelection ? " (behind)" : ""))
                try await self.write(text)
            },
            written: { self.stands.append($0) },
            takesEscape: { self.takesEscape = $0 },
            rewrite: { text, _ in self.rewritten.append(text) },
            look: { _ in ScribeJob(said: "", open: self.place.window) },
            scribe: { said, job in
                self.seen.append(job.open)
                return try await self.scribe(said)
            }))
        session.shortcut = .zero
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
    private func hold(_ session: Session, for mode: Mode = .dictate) async {
        let before = rooms.withLock { $0.count }
        session.take(.begin(mode))
        _ = await soon { rooms.withLock { $0.count } > before }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func whatIsSaidWhileTheKeyIsDownStandsAtTheCursor() async {
        let session = session(["hello there"])
        await hold(session)
        #expect(await soon { muted } && shown.last == .listening(isScribe: false))
        session.take(.finish)
        #expect(shown.last == .working(isScribe: false))
        #expect(await soon { shown.last == .hidden })
        #expect(written == ["hello there"] && !muted && chimes == ["up", "down"])
        #expect(await archive.recent(9).map { "\($0.text), \($0.app)" } == ["hello there, Notes"])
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
        #expect(written == ["hello"] && stands == ["hello"])
        #expect(await archive.recent(1).map { [$0.heard, $0.text] } == [["um hello", "hello"]])
    }

    /// A headset opens slowly, and the key goes up and down again before that.
    @Test func whoeverPressesAgainBeforeTheMicrophoneIsOpenIsHeard() async {
        let session = session(["hello"], isSlow: true)
        await hold(session)
        session.take(.finish)
        await hold(session)
        rooms.withLock { $0.last }?.hear()
        try? await Task.sleep(for: .milliseconds(50))
        session.take(.finish)
        #expect(await soon { shown.last == .hidden } && written == ["hello"])
    }

    @Test func twoQuickOnesAreBothWrittenInTheirOrder() async {
        let session = session(["one", "two"])
        write = { if $0 == "one" { try await Task.sleep(for: .milliseconds(200)) } }
        await hold(session)
        session.take(.finish)
        await hold(session)
        #expect(await soon { muted } && shown.last == .listening(isScribe: false))
        session.take(.finish)
        #expect(await soon { written.count == 2 && shown.last == .hidden })
        #expect(written == ["one", "two"] && !muted)
    }

    @Test func escapeThrowsItAway() async {
        let session = session(["one"])
        // On a busy Mac this can take longer than a slip.
        session.shortest = 60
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
        let (gate, opener) = AsyncStream<Void>.makeStream()
        write = { _ in for await _ in gate { break } }
        await hold(session)
        session.take(.finish)
        await hold(session)
        session.take(.finish)
        #expect(await soon { written == ["one"] })
        session.take(.cancel)
        opener.finish()
        #expect(await soon { await archive.recent(9).count == 2 })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(written == ["one"] && shown.last == .hidden)
    }

    @Test func aShortcutLeavesTheMusicAndTheAnswer() async {
        let session = session(["what does idempotent mean", "", ""])
        scribe = { _ in ScribeAnswer(kind: .answer, text: "Twice is like once") }
        await ask(session)
        // Nothing lasts that long here.
        session.shortcut = .seconds(60)
        await hold(session)
        session.take(.cancel)
        #expect(shown.last == .answer("Twice is like once") && !muted)
        session.shortcut = .zero
        await hold(session)
        #expect(await soon { muted })
        session.take(.cancel)
        #expect(await soon { !muted } && shown.last == .hidden)
    }

    @Test func aLongOneThatWasThrownAwayIsNotLostAndTheBarSaysSo() async {
        let session = session(["a very long story"])
        (session.shortest, session.long) = (0, 0)
        await hold(session)
        session.take(.cancel)
        #expect(await soon { shown.last == .notice("Not written. You find it in your texts", sign: "tray") } && written.isEmpty)
    }

    @Test func whenNothingTakesTheTextTheBarSaysSo() async {
        let session = session(["hello"])
        session.patience = .milliseconds(50)
        write = { _ in throw DeskError.elsewhere }
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.contains(.notice(DeskError.elsewhere.localizedDescription, sign: "doc.on.clipboard")) })
        #expect(await soon { shown.last == .hidden } && stands.isEmpty)
    }

    @Test func whatWasLearnedIsSaidOnlyWhileNobodyTalks() async {
        let session = session([])
        await hold(session)
        session.mention("Learned Paradev", sign: "book")
        #expect(shown.last == .listening(isScribe: false, since: nil))
        session.take(.cancel)
        session.mention("Learned Paradev", sign: "book")
        #expect(shown.last == .notice("Learned Paradev", sign: "book"))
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

    @Test func theLastTextComesOnceMore() async {
        let session = session(["hello"])
        session.take(.again)
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.last == .hidden })
        session.take(.again)
        #expect(await soon { written == ["hello", "hello"] })
        #expect(await archive.recent(9).count == 1)
    }

    @Test func itFitsWhereItIsWrittenAndIsKeptWithoutThat() async {
        place.field = .text(before: "so", selection: "", after: "")
        let session = session(["hello"])
        await hold(session)
        session.take(.finish)
        #expect(await soon { shown.last == .hidden })
        #expect(written == [" hello"])
        #expect(await archive.recent(1).map(\.text) == ["hello"])
    }

    @Test func escapeIsOursOnlyWhileThereIsSomethingToStop() async {
        let session = session(["what is a monad"])
        scribe = { _ in ScribeAnswer(kind: .answer, text: "A way to chain steps.") }
        #expect(!takesEscape)
        await hold(session, for: .scribe)
        #expect(takesEscape)
        session.take(.finish)
        #expect(await soon { if case .answer = shown.last { true } else { false } } && takesEscape)
        session.take(.cancel)
        #expect(shown.last == .hidden && !takesEscape)
    }

    // MARK: Scribe

    /// Says something to Scribe and waits until the bar is gone or shows an answer.
    private func ask(_ session: Session) async {
        await hold(session, for: .scribe)
        session.take(.finish)
        #expect(shown.last == .working(isScribe: true))
        _ = await soon { shown.last != .working(isScribe: true) }
    }

    @Test func whatScribeMakesOfAnOrderStandsAtTheCursor() async {
        let session = session(["tell Sam I'm late"])
        scribe = { _ in ScribeAnswer(kind: .write, text: "running late, sorry") }
        await ask(session)
        #expect(written == ["running late, sorry"] && shown.last == .hidden)
        #expect(await archive.recent(1).map { "\($0.heard) > \($0.text) \($0.isScribe)" } == ["tell Sam I'm late > running late, sorry true"])
    }

    /// By the time the text before it is written, the person can be somewhere else.
    @Test func scribeSeesTheWindowInWhichThePersonTalked() async {
        let session = session(["one", "two"])
        write = { if $0 == "one" { try await Task.sleep(for: .milliseconds(200)) } }
        await hold(session)
        session.take(.finish)
        await hold(session, for: .scribe)
        session.take(.finish)
        try? await Task.sleep(for: .milliseconds(50))
        place.window = "My bank"
        #expect(await soon { written == ["one", "two"] } && seen == ["Ideas"])
    }

    /// The desk knows whether that is what was selected or the last text.
    @Test func aNewVersionTakesThePlaceOfTheOldOne() async {
        let session = session(["shorter"])
        scribe = { _ in ScribeAnswer(kind: .replace, text: "brief") }
        place.field = .text(before: "", selection: "a long text", after: "")
        await ask(session)
        #expect(written.isEmpty && rewritten == ["brief"])
    }

    @Test func somethingNewLeavesTheSelectionAlone() async {
        let session = session(["write a reply to this"])
        scribe = { _ in ScribeAnswer(kind: .write, text: "sure") }
        place.field = .text(before: "", selection: "so", after: "")
        await ask(session)
        #expect(written == [" sure (behind)"])
    }

    @Test func anAnswerWaitsForWhoeverTalksAgain() async {
        let session = session(["what does idempotent mean", "hello"])
        scribe = { _ in
            try await Task.sleep(for: .milliseconds(300))
            return ScribeAnswer(kind: .answer, text: "Twice is like once")
        }
        await hold(session, for: .scribe)
        session.take(.finish)
        await hold(session)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(shown.last == .listening(isScribe: false, since: nil) && !shown.contains(.answer("Twice is like once")))
        session.take(.finish)
        #expect(await soon { shown.last == .answer("Twice is like once") })
        #expect(await soon { written == ["hello"] } && shown.last == .answer("Twice is like once"))
    }

    @Test func nobodyThinksThatATextIsLostWhileTheModelIsPrepared() async {
        let session = session(["hello"])
        session.isGettingReady = true
        #expect(shown.isEmpty)
        await hold(session)
        session.take(.finish)
        #expect(shown.last == .notice("Getting the speech model ready. Your words are kept", sign: "hourglass"))
        #expect(await soon { shown.last == .hidden } && written == ["hello"])
    }

    @Test func anAnswerStaysInTheBarUntilAClick() async {
        let session = session(["what is a monad"])
        scribe = { _ in ScribeAnswer(kind: .answer, text: "A way to chain steps.") }
        await ask(session)
        #expect(shown.last == .answer("A way to chain steps.") && written.isEmpty)
        session.click()
        #expect(shown.last == .hidden)
        #expect(await archive.recent(1).map(\.text) == ["A way to chain steps."])
    }

    @Test func escapeStopsScribeAndKeepsWhatWasSaid() async {
        let session = session(["write a novel"])
        scribe = { _ in
            try await Task.sleep(for: .seconds(20))
            return ScribeAnswer(kind: .write, text: "Chapter one")
        }
        await hold(session, for: .scribe)
        session.take(.finish)
        #expect(await soon { await archive.recent(9).count == 1 })
        session.take(.cancel)
        #expect(await soon { shown.last == .hidden })
        #expect(await archive.recent(1).map(\.text) == ["write a novel"] && written.isEmpty)
    }

    @Test func theBarSaysWhenTheSmallModelHadToWrite() async {
        let session = session(["hello"])
        session.patience = .milliseconds(50)
        scribe = { _ in
            var answer = ScribeAnswer(kind: .write, text: "hello")
            answer.trouble = "No internet, so the small model wrote this"
            return answer
        }
        await ask(session)
        #expect(await soon { shown.last == .hidden })
        #expect(written == ["hello"] && shown.contains(.notice("No internet, so the small model wrote this", sign: "exclamationmark")))
    }
}
