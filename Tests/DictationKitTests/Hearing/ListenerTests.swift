import Foundation
import Synchronization
import Testing
@testable import DictationKit

/// A microphone that hears what a test plays. The first thing it hears is a quiet room.
private final class Tape: SoundSource {
    private struct State {
        var hears: (@Sendable ([Float], Double) -> Void)?, fails: (@Sendable (String) -> Void)?
        var isOpen = false, timesOpened = 0
    }
    private let state = Mutex(State())
    /// What goes wrong when it is opened, or "" when nothing happens at all.
    let trouble: String?
    var isOpen: Bool { state.withLock(\.isOpen) }
    var timesOpened: Int { state.withLock(\.timesOpened) }

    init(trouble: String? = nil) { self.trouble = trouble }

    func connect(_ hears: @escaping @Sendable ([Float], Double) -> Void, _ fails: @escaping @Sendable (String) -> Void) -> Tape {
        state.withLock { ($0.hears, $0.fails) = (hears, fails) }
        return self
    }

    func start() {
        state.withLock { ($0.isOpen, $0.timesOpened) = (true, $0.timesOpened + 1) }
        switch trouble {
        case nil: play(0.2, loud: false)
        case "": break
        case let trouble?: fail(trouble)
        }
    }

    func stop() { state.withLock { $0.isOpen = false } }

    /// As many seconds of a voice, or of the quiet room, in pieces like those of a real microphone. Ten syllables a second.
    func play(_ seconds: Double, loud: Bool) {
        let hears = state.withLock(\.hears)
        for i in 0..<Int((seconds * 100).rounded()) {
            let volume: Float = loud && i % 10 < 7 ? 0.1 : 0.0005
            hears?((0..<160).map { $0 % 2 == 0 ? volume : -volume }, 16_000)
        }
    }

    func fail(_ reason: String) { state.withLock(\.fails)?(reason) }
}

/// Writes "la" for every syllable.
private actor Singer: Hearing {
    private(set) var loads = 0, isLoaded = false, isDeaf = false
    /// How many seconds it was given each time.
    private(set) var reads: [Double] = []
    /// What it cannot read, by its length in seconds, and how many times.
    private var stumbles: [ClosedRange<Double>] = []
    private var isHeld: Bool, held: [CheckedContinuation<Void, Never>] = []
    private var trouble: String?

    /// `isHeld`: loading takes until `release`.
    init(isHeld: Bool = false, trouble: String? = nil) { (self.isHeld, self.trouble) = (isHeld, trouble) }

    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        loads += 1
        if isHeld { await withCheckedContinuation { held.append($0) } }
        if let trouble { throw HearingError(trouble) }
        isLoaded = true
    }

    func read(_ sound: [Float]) throws -> String {
        let seconds = Double(sound.count) / 16_000, stumble = stumbles.firstIndex { $0.contains(seconds) }
        reads.append(seconds)
        if let stumble { stumbles.remove(at: stumble) }
        guard isLoaded, stumble == nil else { throw HearingError("It was not read") }
        return isDeaf ? "" : Array(repeating: "la", count: sound.count { abs($0) > 0.05 } / 1120).joined(separator: " ")
    }

    func stumble(over lengths: ClosedRange<Double>...) { stumbles = lengths }

    func rest() { isLoaded = false }

    /// Does not understand a word from now on.
    func beDeaf() { isDeaf = true }

    func release(trouble: String? = nil) {
        (isHeld, self.trouble) = (false, trouble)
        held.forEach { $0.resume() }
        held = []
    }
}

@Suite(.timeLimit(.minutes(1))) final class ListenerTests {
    private let drafts = URL.temporaryDirectory.appending(path: "listener-\(UUID().uuidString)")
    private var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: drafts.path)) ?? [] }

    deinit { try? FileManager.default.removeItem(at: drafts) }

    private func listener(_ tape: Tape, _ singer: Singer = Singer(), mayListen: Bool = true, modelStays: Duration = .seconds(600)) -> Listener {
        var parts = Listener.Parts()
        parts.ears = singer
        (parts.models, parts.drafts) = (URL.temporaryDirectory, drafts)
        // What is loud for more than half a second is a voice here.
        parts.hasVoice = { $0.count { abs($0) > 0.05 } > 5600 }
        parts.mayListen = { mayListen }
        parts.source = { tape.connect($0, $1) }
        parts.modelStays = modelStays
        return Listener(parts: parts)
    }

    /// Waits for something that happens in the background, and no longer than a few seconds.
    private func soon(_ isTrue: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await isTrue() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test func whatIsSaidBetweenBeginAndFinishComesBackAsText() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        #expect(tape.isOpen)
        tape.play(0.3, loud: true)
        #expect(await soon { listener.meter.level(at: Date.timeIntervalSinceReferenceDate) > 0 })
        tape.play(0.2, loud: false)
        let heard = await listener.finish()
        #expect(heard.text == "la la la" && heard.problem == nil && !tape.isOpen)
        // All of it is there, from the first moment on.
        #expect(abs(heard.seconds - 0.7) < 0.011)
        #expect(await listener.finish() == Heard())
    }

    /// People let go of the key on the last sound.
    @Test func theLastWordIsHeardToItsEnd() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(0.3, loud: true)
        let heard = Task { await listener.finish() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(tape.isOpen)
        tape.play(0.1, loud: true)
        // It is over after a tenth of a second of silence, and the rest is not waited for.
        tape.play(0.25, loud: false)
        let whole = await heard.value
        #expect(whole.text == "la la la la" && whole.seconds < 0.8)
    }

    @Test func aVoiceThatGoesOnIsNotWaitedFor() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(0.3, loud: true)
        let heard = Task { await listener.finish() }
        try await Task.sleep(for: .milliseconds(50))
        tape.play(1, loud: true)
        #expect(abs(await heard.value.seconds - 0.8) < 0.011)
    }

    @Test func aMicrophoneThatFallsSilentDoesNotHoldItUp() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(0.3, loud: true)
        #expect(await listener.finish().text == "la la la")
    }

    @Test func theMicrophoneDoesNotWaitForTheModel() async throws {
        let tape = Tape(), singer = Singer(isHeld: true), listener = listener(tape, singer)
        try await listener.begin()
        tape.play(0.2, loud: true)
        tape.play(0.2, loud: false)
        let heard = Task { await listener.finish() }
        #expect(await soon { !tape.isOpen })
        await singer.release()
        #expect(await heard.value.text == "la la")
        #expect(await singer.loads == 1)
    }

    @Test func withoutPermissionItStaysClosed() async {
        let tape = Tape(), listener = listener(tape, mayListen: false)
        await #expect(throws: HearingError.self) { try await listener.begin() }
        #expect(tape.timesOpened == 0)
    }

    @Test func aMicrophoneThatDoesNotOpenSaysWhy() async {
        let tape = Tape(trouble: "There is no microphone"), listener = listener(tape)
        await #expect(throws: HearingError("There is no microphone")) { try await listener.begin() }
        #expect(!tape.isOpen)
    }

    @Test func whoeverLetsGoBeforeItIsOpenIsTold() async throws {
        let tape = Tape(trouble: ""), listener = listener(tape)
        let beginning = Task { try await listener.begin() }
        #expect(await soon { tape.isOpen })
        #expect(await listener.finish() == Heard(problem: "The microphone was not open yet"))
        #expect(try await !beginning.value && !tape.isOpen)
    }

    /// With a headset that opens slowly, the key can go down a second time before that.
    @Test func theFirstPressKnowsThatASecondOneHasTakenItsPlace() async throws {
        let tape = Tape(trouble: ""), listener = listener(tape)
        let first = Task { try await listener.begin() }
        #expect(await soon { tape.isOpen })
        let second = Task { try await listener.begin() }
        #expect(try await !first.value)
        tape.play(0.2, loud: false)
        #expect(try await second.value)
        tape.play(0.3, loud: true)
        tape.play(0.2, loud: false)
        #expect(await listener.finish().text == "la la la")
    }

    @Test func whatWasHeardBeforeTheMicrophoneWentAwayIsRead() async throws {
        let tape = Tape(), listener = listener(tape), lost = Mutex("")
        try await listener.begin { reason in lost.withLock { $0 = reason } }
        tape.play(0.3, loud: true)
        tape.fail("There is no microphone")
        #expect(await soon { lost.withLock { $0 } == "There is no microphone" })
        let heard = await listener.finish()
        #expect(heard.text == "la la la" && heard.problem == "There is no microphone")
    }

    @Test func whatCannotBeReadIsNotLostAndTheModelIsTriedAgain() async throws {
        let tape = Tape(), singer = Singer(trouble: "No internet"), listener = listener(tape, singer)
        await #expect(throws: HearingError("No internet")) { try await listener.load() }
        try await listener.begin()
        tape.play(0.3, loud: true)
        tape.play(0.2, loud: false)
        let heard = await listener.finish()
        #expect(heard.text.isEmpty && heard.problem == "No internet" && abs(heard.seconds - 0.7) < 0.011)
        await singer.release()
        try await listener.begin()
        #expect(await listener.finish().problem == nil)
    }

    @Test func theModelLeavesTheMemoryAndComesBack() async throws {
        let tape = Tape(), singer = Singer(), listener = listener(tape, singer, modelStays: .milliseconds(30))
        try await listener.load()
        #expect(await soon { await !singer.isLoaded })
        try await listener.begin()
        #expect(await soon { await singer.isLoaded })
        // Not while somebody speaks, however long that takes.
        try await Task.sleep(for: .milliseconds(100))
        #expect(await singer.isLoaded)
        tape.play(0.2, loud: true)
        tape.play(0.2, loud: false)
        #expect(await listener.finish().text == "la la")
        #expect(await soon { await !singer.isLoaded })
    }

    /// When the key goes up, only what came after the last cut is left.
    @Test func aLongDictationIsReadWhileItGoesOn() async throws {
        let tape = Tape(), singer = Singer(), listener = listener(tape, singer)
        try await listener.begin()
        tape.play(33, loud: true)
        tape.play(0.15, loud: false)
        tape.play(2, loud: true)
        #expect(await soon { await singer.reads.count == 1 })
        tape.play(4, loud: true)
        #expect(await soon { await singer.reads.count == 2 })
        tape.play(0.2, loud: false)
        let heard = await listener.finish(), reads = await singer.reads
        #expect(heard.text.split(separator: " ").count == 390 && reads.count == 3)
        // Up to the quietest place, five seconds on both sides of it, and the rest.
        #expect(zip(reads, [33.25, 10, 6.3]).allSatisfy { abs($0 - $1) < 0.05 }, "\(reads)")
    }

    /// Whoever pauses may have finished, so it is read then. If they go on, it is read again with the rest.
    @Test func theTextIsBegunBeforeTheKeyGoesUp() async throws {
        let tape = Tape(), singer = Singer(), listener = listener(tape, singer)
        try await listener.begin()
        for (syllables, reads) in [(5, 1), (3, 2)] {
            tape.play(Double(syllables) / 10, loud: true)
            tape.play(0.3, loud: false)
            #expect(await soon { await singer.reads.count == reads })
        }
        #expect(await listener.finish().text.split(separator: " ").count == 8)
        #expect(await singer.reads.count == 2)
    }

    /// Eleven minutes must not be lost because of half a minute.
    @Test(arguments: [(1, 378...380, nil), (2, 78...82, "A part of it could not be read")])
    func aPieceThatCannotBeReadDoesNotTakeTheOthersAlong(times: Int, syllables: ClosedRange<Int>, problem: String?) async throws {
        let tape = Tape(), singer = Singer(), listener = listener(tape, singer)
        await times == 1 ? singer.stumble(over: 30...35) : singer.stumble(over: 30...35, 30...35)
        try await listener.begin()
        tape.play(35, loud: true)
        tape.play(0.15, loud: false)
        tape.play(3, loud: true)
        tape.play(0.2, loud: false)
        let heard = await listener.finish()
        #expect(heard.problem == problem && heard.seconds > 38)
        #expect(syllables.contains(heard.text.split(separator: " ").count))
    }

    @Test func tellsAVoiceThatNobodyUnderstoodFromACough() async throws {
        let tape = Tape(), singer = Singer(), listener = listener(tape, singer)
        for (syllables, hadVoice) in [(1, false), (9, true)] {
            await singer.beDeaf()
            try await listener.begin()
            tape.play(Double(syllables) / 10, loud: true)
            tape.play(0.2, loud: false)
            let heard = await listener.finish()
            #expect(heard.text.isEmpty && heard.problem == nil && heard.hadVoice == hadVoice)
        }
    }

    // MARK: When the app ends in the middle

    @Test func whatSomebodyIsSayingIsOnTheDiskUntilItsTextIsSaved() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(2, loud: true)
        #expect(await soon { files.count == 1 })
        #expect(await listener.leftOver().isEmpty)
        tape.play(0.2, loud: false)
        let heard = await listener.finish()
        #expect(files.count == 1)
        heard.discardDraft()
        #expect(await soon { files.isEmpty })
    }

    @Test func whatWasLeftBehindIsReadAtTheNextStart() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(2.5, loud: true)
        #expect(await soon { files.count == 1 })
        try await Task.sleep(for: .milliseconds(100))
        // A file without a lock, like one of an app that was killed.
        let left = drafts.appending(path: "1700000000000.pcm")
        try FileManager.default.copyItem(at: drafts.appending(path: files[0]), to: left)
        await listener.drop()
        for (syllables, problem) in [(18...23, nil), (0...0, "What you said could not be read")] {
            let found = await listener.leftOver()
            #expect(found.map(\.start) == [Date(timeIntervalSince1970: 1_700_000_000)])
            #expect(found.allSatisfy { syllables.contains($0.heard.text.split(separator: " ").count) && $0.heard.problem == problem && $0.heard.seconds >= 2 })
        }
        await listener.leftOver().first?.heard.discardDraft()
        #expect(await soon { files.isEmpty })
    }

    @Test func whatIsDroppedIsForgotten() async throws {
        let tape = Tape(), listener = listener(tape)
        try await listener.begin()
        tape.play(0.3, loud: true)
        await listener.drop()
        #expect(!tape.isOpen && files.isEmpty)
        #expect(await listener.finish() == Heard())
        try await listener.begin()
        tape.play(0.1, loud: true)
        tape.play(0.2, loud: false)
        #expect(await listener.finish().text == "la")
    }

    @Test func theNextDictationCanBeginWhileTheLastOneIsRead() async throws {
        let tape = Tape(), singer = Singer(isHeld: true), listener = listener(tape, singer)
        try await listener.begin()
        tape.play(0.3, loud: true)
        tape.play(0.2, loud: false)
        let first = Task { await listener.finish() }
        #expect(await soon { !tape.isOpen })
        try await listener.begin()
        tape.play(0.1, loud: true)
        await singer.release()
        #expect(await first.value.text == "la la la")
        #expect(tape.isOpen)
        tape.play(0.2, loud: false)
        #expect(await listener.finish().text == "la")
    }
}
