import Foundation
import Synchronization

/// One conversation with Claude Code, in a process of its own. Both sides write JSON, one message on each line.
public final class ClaudeProcess: Driver {
    private struct Look {
        let id = UUID()
        let message: Data
        let answer: AsyncThrowingStream<String, Error>.Continuation
        var hasBegun = false
        var hasText = false
        /// The answer has been written to its end.
        var isWhole = false
        /// Nobody reads the answer any more, and Claude Code has been told to stop.
        var isStopped = false
    }

    private struct State {
        var isRunning = true
        /// The first one is being answered. The others wait, because Claude Code answers messages that arrive together as if they were one.
        var looks: [Look] = []
        /// The beginning of a line that has not arrived completely.
        var rest = Data()
        /// The kind of trouble that Claude Code has reported about the current look.
        var trouble: String?
        /// Set while the plan is used up.
        var limitEnds: Date?
        /// Set when answers would cost money. It is said only once, so it has to be remembered.
        var cost: DriverError?
        /// How many bytes have been sent. Claude Code sends all of them again with every look.
        var sent = 0
    }

    static let stoppedError = DriverError.failed(
        "Claude Code stopped. Try again. If it happens again, open Terminal and type: claude update")
    static let brokenConnection = DriverError.failed("The connection to Claude broke off. Try again.")
    private static var interrupt: Data {
        Data(#"{"type":"control_request","request_id":"\#(UUID())","request":{"subtype":"interrupt"}}"#.utf8)
    }
    private let process: Process
    private let input = Pipe()
    /// A full pipe makes the writer wait, so writing has a queue of its own.
    private let writing = DispatchQueue(label: "DictationKit.claude")
    private let limit: Duration
    private let wait: TimeInterval
    private let state = Mutex(State())
    /// Those that run, so that none outlives the app.
    private static let running = Mutex<Set<pid_t>>([])

    /// `limit` is how long Claude Code may take to stop an answer, and `wait` how many seconds to begin one.
    init(_ program: URL, _ arguments: [String], in folder: URL, limit: Duration = .seconds(3), wait: TimeInterval = 10) throws {
        let process = Process(), output = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.environment = Self.environment()
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Without a handler, Foundation keeps every process and its open files for as long as the app runs.
        process.terminationHandler = { _ in }
        try process.run()
        _ = Self.running.withLock { $0.insert(process.processIdentifier) }
        (self.limit, self.wait) = (limit, wait)
        self.process = process
        // Without this, writing to a process that has just ended would end the app as well.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard data.isEmpty else { self?.take(data); return }
            handle.readabilityHandler = nil
            self?.end(with: Self.stoppedError)
        }
    }

    deinit { end() }

    public var isRunning: Bool { state.withLock { $0.isRunning } }

    public func look(_ message: String, picture: Data?) -> AsyncThrowingStream<String, Error> {
        let (pieces, answer) = AsyncThrowingStream<String, Error>.makeStream()
        let look = Look(message: Self.message(message, picture), answer: answer)
        answer.onTermination = { [weak self, id = look.id] end in
            if case .cancelled = end { self?.cancel(id) }
        }
        state.withLock { state in
            guard state.isRunning else { return answer.finish(throwing: Self.stoppedError) }
            if let cost = state.cost { return answer.finish(throwing: cost) }
            state.looks.append(look)
            if state.looks.count == 1 { send(look, &state) }
        }
        return pieces
    }

    public func end() { end(with: CancellationError()) }

    /// For the moment the app quits, when there is no time to end them one by one.
    public static func endAll() {
        for process in running.withLock({ $0 }) { kill(process, SIGTERM) }
    }

    private func end(with error: Error) {
        let before = state.withLock { state in
            defer { (state.isRunning, state.looks) = (false, []) }
            return state
        }
        guard before.isRunning else { return }
        for look in before.looks { look.answer.finish(throwing: error) }
        process.terminate()
        _ = Self.running.withLock { $0.remove(process.processIdentifier) }
        // In case it does not listen any more.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func cancel(_ id: UUID) {
        state.withLock { state in
            if state.looks.first?.id == id { stop(&state.looks[0]) } else { state.looks.removeAll { $0.id == id } }
        }
    }

    /// Claude Code itself waits a minute for an answer to begin, because a slow line needs that for many pictures.
    /// A person who waits for their Mac wants to know sooner when nothing comes.
    private func send(_ look: Look, _ state: inout State) {
        write(look.message)
        state.sent += look.message.count
        let patience = wait + Double(state.sent) / 32_000
        Task { [weak self, id = look.id] in
            try? await Task.sleep(for: .seconds(patience))
            self?.state.withLock { state in
                guard let look = state.looks.first, look.id == id, !look.hasBegun, !look.isStopped else { return }
                look.answer.finish(throwing: Self.brokenConnection)
                self?.stop(&state.looks[0])
            }
        }
    }

    /// The look stays the first one until Claude Code has confirmed its end. Then the next one is sent.
    private func stop(_ look: inout Look) {
        look.isStopped = true
        write(Self.interrupt)
        Task { [weak self, limit, id = look.id] in
            try? await Task.sleep(for: limit)
            if self?.state.withLock({ $0.looks.first?.id }) == id { self?.end(with: Self.stoppedError) }
        }
    }

    private func write(_ line: Data) {
        writing.async { [input] in try? input.fileHandleForWriting.write(contentsOf: line + Data("\n".utf8)) }
    }

    private func take(_ data: Data) {
        state.withLock { state in
            var lines = (state.rest + data).split(separator: 10, omittingEmptySubsequences: false)
            state.rest = Data(lines.removeLast())
            for line in lines {
                guard let line = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                take(line, &state)
            }
        }
    }

    private func take(_ line: [String: Any], _ state: inout State) {
        guard let look = state.looks.first else { return }
        let event = line["event"] as? [String: Any]
        switch (event ?? line)["type"] as? String {
        case "system" where look.isStopped:
            // An interrupt gets lost when it arrives before Claude Code has begun with the message.
            write(Self.interrupt)
        case "system" where !["none", "oauth", nil].contains(line["apiKeySource"] as? String):
            refuse(.missing("Claude Code pays with an API key here, not with a plan. Open Terminal and type: claude auth login"), &state)
        case "message_start" where look.hasText && !look.isStopped:
            // After a broken connection Claude Code asks again by itself, and the answer starts from the beginning.
            // Its first steps may have been carried out already, so nobody must read them twice.
            look.answer.finish(throwing: Self.brokenConnection)
            stop(&state.looks[0])
        case "message_start",
             "system" where line["subtype"] as? String == "thinking_tokens":
            state.looks[0].hasBegun = true
        case "content_block_delta":
            guard let text = (event?["delta"] as? [String: Any])?["text"] as? String else { break }
            state.looks[0].hasText = true
            look.answer.yield(text)
        case "message_delta":
            state.looks[0].isWhole = true
        case "rate_limit_event":
            let info = line["rate_limit_info"] as? [String: Any]
            let ends = info?["status"] as? String == "rejected" ? info?["resetsAt"] as? Double : nil
            state.limitEnds = ends.map(Date.init(timeIntervalSince1970:))
            // With extra usage switched on, Claude Code goes on after the plan is used up, and every answer costs money.
            if info?["isUsingOverage"] as? Bool == true { refuse(Self.usedUp(until: state.limitEnds), &state) }
        case "assistant":
            state.looks[0].hasBegun = true
            state.trouble = line["error"] as? String
        case "result":
            let whole = line["result"] as? String ?? "", isGood = line["is_error"] as? Bool != true
            // Without partial messages, the answer comes only here. What was said between its tools is not part of it.
            if isGood, !look.hasText { look.answer.yield(whole) }
            // The first sentence says what is wrong. The others are for people who use it in a terminal.
            let said = whole.components(separatedBy: ". ")[0]
            let error: DriverError? = switch (state.trouble, state.limitEnds) {
            case _ where isGood:
                // Sometimes it gets the rest of a broken answer in another way. That one is new from the beginning as well.
                look.isWhole || !look.hasText ? nil : Self.brokenConnection
            case ("authentication_failed", _):
                .missing("Claude Code is not signed in. Open Terminal and type: claude auth login")
            case ("rate_limit", let end?):
                Self.usedUp(until: end)
            case ("billing_error", _), ("oauth_org_not_allowed", _):
                .missing(said)
            case _ where said.contains("safeguards"):
                .failed("Claude declined this.")
            case ("server_error", _), ("rate_limit", _):
                .failed("Claude could not answer. Try again in a moment.")
            default:
                .failed("Claude could not answer: \(said)")
            }
            look.answer.finish(throwing: error)
            state.trouble = nil
            state.looks.removeFirst()
            if let next = state.looks.first { send(next, &state) }
        default:
            break
        }
    }

    private static func usedUp(until end: Date?) -> DriverError {
        .limit("Your Claude plan is used up" + (end.map { " until \($0.formatted(.dateTime.weekday().hour().minute()))" } ?? "") + ".")
    }

    /// Nothing may be paid for that the person did not switch on in this app.
    private func refuse(_ cost: DriverError, _ state: inout State) {
        state.cost = cost
        state.looks[0].answer.finish(throwing: cost)
        stop(&state.looks[0])
    }

    private static func message(_ text: String, _ picture: Data?) -> Data {
        // The title of a window can end in half an emoji, and JSON has no way to write that.
        var text = text
        text.makeContiguousUTF8()
        let image = picture.map { ["type": "base64", "media_type": "image/jpeg", "data": $0.base64EncodedString()] }
        let content: [[String: Any]?] = [["type": "text", "text": text], image.map { ["type": "image", "source": $0] }]
        return try! JSONSerialization.data(withJSONObject: [
            "type": "user", "message": ["role": "user", "content": content.compactMap(\.self)],
        ])
    }

    private static func environment() -> [String: String] {
        var all = Shell.withoutKeys
        // Without these it keeps quiet about a broken connection for many minutes, even when the app has gone meanwhile.
        all["CLAUDE_CODE_MAX_RETRIES"] = "2"
        all["API_TIMEOUT_MS"] = "60000"
        all["CLAUDE_BYTE_STREAM_IDLE_TIMEOUT_MS"] = "20000"
        return all
    }
}
