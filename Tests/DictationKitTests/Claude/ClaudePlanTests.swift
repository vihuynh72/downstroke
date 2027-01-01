import Foundation
import Testing
@testable import DictationKit

/// Runs against a small program that speaks like Claude Code. What it does depends on a word in the message.
@Suite(.timeLimit(.minutes(1))) final class ClaudePlanTests {
    static let script = #"""
    #!/bin/sh
    # Asked like a shell, it knows where it is itself.
    [ "$1" = -l ] && { PATH="/nowhere:${0%/*}"; eval "$4"; exit; }
    say() { printf '%s\n' "$1"; }
    event() { say '{"type":"stream_event","event":{"type":"'"$1"'","delta":{"text":"'"$2"'"}}}'; }
    text() { event content_block_delta "$1"; }
    result() { say '{"type":"result","is_error":'"$1"',"result":"Too busy. See the manual."}'; }
    trouble() { say '{"type":"assistant","error":"'"$1"'"}'; result true; }
    limit() { say '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"'"$1"'}}'; trouble rate_limit; }
    interrupted() { read -r next; case $next in *interrupt*) result true ;; esac; }
    say $$ >> pids
    looks=0
    while read -r line; do
        looks=$((looks + 1))
        [ -e signed-out ] && { trouble authentication_failed; continue; }
        case $line in
        # The first interrupt comes before it has begun with the message, and gets lost.
        *early*) read -r lost; say '{"type":"system"}'; interrupted; continue ;;
        *long*) text one; interrupted; continue ;;
        *again*) text one; event message_start; text one; interrupted; continue ;;
        *half*) text one; result false; continue ;;
        *whole*) result false; continue ;;
        *thinks*) say '{"type":"system","subtype":"thinking_tokens"}'; sleep 0.8; result false; continue ;;
        *login*) trouble authentication_failed; continue ;;
        *declined*) say '{"type":"result","is_error":true,"result":"API Error: The safeguards flagged this message. See more."}'; continue ;;
        *busy*) limit; continue ;;
        *full*) limit ',"resetsAt":1800000000'; continue ;;
        *paid*) say '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1800000000,"isUsingOverage":true}}'
            interrupted; continue ;;
        *with_a_key*) say '{"type":"system","apiKeySource":"ANTHROPIC_API_KEY"}'; interrupted; continue ;;
        *silent*) interrupted; continue ;;
        *Nothing*) [ -e silent ] && { interrupted; continue; }; text ready ;;
        *deaf*) trap '' TERM; text one; while [ $((looks += 1)) -lt 999 ]; do sleep 0.1; done; exit ;;
        *die*) text one; exit 3 ;;
        *closed*) exec 0<&-; text one; event message_delta; result false; sleep 0.2; exit ;;
        *junk*) say 'Warning: {'; say ''; say '[1]'; say '{"type":"stream_event"}'; printf '{"type":"stream_ev'; sleep 0.05
            say 'ent","event":{"type":"content_block_delta","delta":{"text":"still here"}}}' ;;
        *picture*AQID*) event message_start; text 'click 1\n'; text lo; text ok ;;
        *keys*) text "$(env | grep -E '^(CLAUDE|ANTHROPIC)' | grep -cvE '_(RETRIES|TIMEOUT_MS)=') keys"
            ;;
        *) text "look $looks" ;;
        esac
        event message_delta; result false
    done
    """#

    static let brokeOff = "\(ClaudeProcess.brokenConnection)", hasStopped = "\(ClaudeProcess.stoppedError)"
    static let end = Date(timeIntervalSince1970: 1_800_000_000).formatted(.dateTime.weekday().hour().minute())

    static let withAKey = "Claude Code pays with an API key here, not with a plan. Open Terminal and type: claude auth login"

    /// What is said to one process, one word after the other, and everything that is read then.
    static let talks: [(say: String, read: [String])] = [
        ("picture junk count", ["click 1\n", "lo", "ok", "still here", "look 3"]),
        // It starts over after a broken connection, or gets the whole answer in another way.
        ("again count", ["one", brokeOff, "look 2"]), ("half count", ["one", brokeOff, "look 2"]),
        // Without partial messages all of it comes at the end.
        ("whole count", ["Too busy. See the manual.", "look 2"]),
        ("die count", ["one", hasStopped, hasStopped]),
        // It hears nothing any more. Writing to it must not end the app.
        ("closed count", ["one", hasStopped]),
        ("login", ["\(DriverError.missing("Claude Code is not signed in. Open Terminal and type: claude auth login"))"]),
        ("declined", ["\(DriverError.failed("Claude declined this."))"]),
        // The servers are busy, which has nothing to do with the plan.
        ("busy", ["\(DriverError.failed("Claude could not answer. Try again in a moment."))"]),
        ("full", ["\(DriverError.limit("Your Claude plan is used up until \(end)."))"]),
        ("keys", ["0 keys"]),
        // Nothing may cost money: not after the plan is used up, and not with a key. It is said once and counts from then on.
        ("paid count", Array(repeating: "\(DriverError.limit("Your Claude plan is used up until \(end)."))", count: 2)),
        ("with_a_key count", Array(repeating: "\(DriverError.missing(withAKey))", count: 2)),
    ]

    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var program: URL { folder.appending(path: "claude") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: program.path, contents: Data(Self.script.utf8), attributes: [.posixPermissions: 0o755])
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func claude(limit: Duration = .seconds(20), wait: TimeInterval = 20) throws -> ClaudeProcess {
        try ClaudeProcess(program, [], in: folder, limit: limit, wait: wait)
    }

    func plan(patience: Duration = .seconds(60)) -> ClaudePlan {
        ClaudePlan(model: "any", system: "", program: { [program] in program }, folder: folder, patience: patience)
    }

    /// The pieces of an answer, and in the end the error if there is one.
    func read(_ driver: any Driver, _ message: String = "count") async -> [String] {
        var all: [String] = []
        let answer = driver.look(message, picture: Data([1, 2, 3]))
        do { for try await piece in answer { all.append(piece) } } catch { all.append("\(error)") }
        return all
    }

    /// The processes that were started here, the oldest first.
    var pids: [pid_t] {
        let text = try? String(contentsOf: folder.appending(path: "pids"), encoding: .utf8)
        return text?.split(separator: "\n").compactMap { pid_t($0) } ?? []
    }

    /// Whether it becomes true within three seconds.
    func soon(within limit: Duration = .seconds(3), _ isTrue: () throws -> Bool) async throws -> Bool {
        let start = ContinuousClock.now
        while try !isTrue(), .now - start < limit { try await Task.sleep(for: .milliseconds(10)) }
        return try isTrue()
    }

    func firstIsGone() async throws -> Bool { try await soon { pids.first.map { kill($0, 0) } == -1 } }

    @Test(arguments: talks) func isReadAsItShouldBe(talk: (say: String, read: [String])) async throws {
        setenv("ANTHROPIC_API_KEY", "a key that would pay", 1)
        let claude = try claude()
        var all: [String] = []
        for message in talk.say.split(separator: " ") { all += await read(claude, String(message)) }
        #expect(all == talk.read)
    }

    /// One is cancelled in the middle, the other one before Claude Code has begun with it.
    @Test(arguments: ["long", "early"]) func theNextLookFollowsOneThatWasCancelled(message: String) async throws {
        let claude = try claude()
        var answer: AsyncThrowingStream? = claude.look(message, picture: nil)
        if message == "long" { for try await _ in answer! { break } }
        // Given up while it waits in line, so it is never sent.
        _ = claude.look("count", picture: nil)
        answer = nil
        #expect(await read(claude) == ["look 2"])
    }

    @Test func aProcessThatDoesNotStopIsEnded() async throws {
        let claude = try claude(limit: .milliseconds(50))
        for try await _ in claude.look("deaf", picture: nil) { break }
        #expect(await read(claude) == [Self.hasStopped])
        #expect(try await firstIsGone())
    }

    @Test func aSilentConnectionIsGivenUp() async throws {
        let claude = try claude(wait: 0.1)
        #expect(await read(claude, "silent") == [Self.brokeOff])
        #expect(await read(claude) == ["look 2"])
    }

    @Test func anAnswerThatHasBegunMayTakeLong() async throws {
        let claude = try claude(wait: 0.4)
        #expect(await read(claude) == ["look 1"])
        #expect(await read(claude, "thinks") == ["Too busy. See the manual."])
    }

    /// The title of a window can be cut in the middle of an emoji.
    @Test func halfAnEmojiIsSent() async throws {
        let title = String(decoding: [0xD83C] as [UInt16], as: UTF16.self) + ((NSString(string: "🌊").substring(to: 1)) as String)
        #expect(await read(try claude(), "count \(title)") == ["look 1"])
    }

    @Test func aRequestDoesNotWaitForTheGreeting() async throws {
        try Data().write(to: folder.appending(path: "silent"))
        let plan = plan()
        let greeting = Task { await plan.warmUp() }
        #expect(try await soon { pids.count == 1 })
        let first = try await plan.next()
        let start = ContinuousClock.now
        #expect(await read(first) == ["look 2"])
        #expect(ContinuousClock.now - start < .seconds(2))
        await greeting.value
    }

    @Test func nothingArrivesAfterTheEnd() async throws {
        let claude = try claude()
        await #expect(throws: CancellationError.self) {
            for try await piece in claude.look("long", picture: nil) {
                #expect(piece == "one")
                claude.end()
            }
        }
        #expect(try await firstIsGone())
    }

    @Test func theNextProcessIsReady() async throws {
        let plan = plan()
        await plan.warmUp()
        await plan.warmUp()
        #expect(pids.count == 1)
        let first = try await plan.next()
        #expect(try await soon { pids.count == 2 })
        // The first look of each was spent on getting ready.
        #expect(await read(first) == ["look 2"])
        #expect(await read(try await plan.next()) == ["look 2"])
    }

    /// Not for longer than its time, and not at all when it could not get ready.
    @Test(arguments: [true, false]) func aProcessDoesNotWaitForEver(isSignedIn: Bool) async throws {
        let signedOut = folder.appending(path: "signed-out")
        if !isSignedIn { try Data().write(to: signedOut) }
        let plan = plan(patience: isSignedIn ? .milliseconds(50) : .seconds(60))
        await plan.warmUp()
        #expect(try await firstIsGone())
        try? FileManager.default.removeItem(at: signedOut)
        #expect(await read(try await plan.next()) == ["look 1"])
    }

    @Test func nothingIsLeftWithoutThePlan() async throws {
        await plan().warmUp()
        #expect(try await firstIsGone())
    }

    /// An app that was opened from the Finder may have no more than 256.
    @Test func noFilesStayOpen() async throws {
        func openFiles() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count }
        let before = try openFiles()
        for _ in 0..<100 { _ = await read(try claude()) }
        // Two for each process would be 200, for ever. The other tests have hundreds of their own at first, and give them back.
        #expect(try await soon(within: .seconds(40)) { try openFiles() < before + 120 })
    }

    @Test func theProgramIsSearchedFor() async throws {
        #expect(ClaudePlan.find(with: program.path)?.path == program.path)
        let nowhere = ClaudePlan(model: "any", system: "", program: { nil }, folder: folder)
        let error = DriverError.missing("Claude Code is not installed. Get it at claude.com/claude-code and sign in.")
        await #expect(throws: error) { _ = try await nowhere.next() }
    }
}
