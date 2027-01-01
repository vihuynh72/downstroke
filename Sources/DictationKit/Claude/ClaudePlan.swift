import Foundation
import Synchronization

/// Claude on the person's own plan: it runs the `claude` program (Claude Code) that they have installed and signed in to.
/// Every conversation gets a process of its own, because a fresh one answers fastest, and the next one is kept ready.
public final class ClaudePlan: DriverSource {
    private let program: @Sendable () -> URL?
    private let arguments: [String]
    private let folder: URL
    private let patience: Duration
    private let keepsOneReady: Bool
    /// The process that waits for the next conversation.
    private let ready = Mutex<(process: ClaudeProcess, hello: Task<Bool, Never>)?>(nil)

    /// `system` is what the model is told before everything else. `patience` is how long a process waits for a conversation.
    /// `rights` are the options for what it may use. As they are, it has no tools and can only read and answer.
    /// `folder` is where the program runs, one that belongs to the app. One that is needed only now and then need not be ready for the next.
    public init(model: String, effort: String? = nil, system: String,
                rights: [String] = ["--include-partial-messages", "--tools", "", "--strict-mcp-config"],
                program: @escaping @Sendable () -> URL? = { find() }, folder: URL, patience: Duration = .seconds(600),
                keepsOneReady: Bool = true) {
        self.program = program
        self.folder = folder
        self.patience = patience
        self.keepsOneReady = keepsOneReady
        // The person's own settings and a saved history stay out of it. `--bare` would not use the plan.
        arguments = ["-p", "--model", model, "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                     "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence", "--system-prompt", system]
            + rights + (effort.map { ["--effort", $0] } ?? [])
    }

    public func warmUp() async {
        let new = ready.withLock { waiting -> (process: ClaudeProcess, hello: Task<Bool, Never>)? in
            guard waiting?.process.isRunning != true else { return nil }
            waiting = (try? start()).map { new in
                // The first answer of a process is slow, so it is spent on nothing.
                let hello = new.look("Nothing to do yet. Answer only with the word: ready", picture: nil)
                return (new, Task { (try? await hello.reduce("", +)) != nil })
            }
            return waiting
        }
        guard let new else { return }
        let isWarm = await new.hello.value
        Task { [weak self, weak process = new.process, patience] in
            // One that failed is not kept: it would not notice that the person has signed in meanwhile.
            if isWarm { try? await Task.sleep(for: patience) }
            self?.ready.withLock { waiting in
                // Otherwise a conversation has taken it meanwhile.
                guard waiting?.process === process else { return }
                waiting?.process.end()
                waiting = nil
            }
        }
    }

    public func next() async throws -> any Driver {
        defer { if keepsOneReady { Task { await warmUp() } } }
        let waiting = ready.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        // A request does not wait for a greeting that is still under way.
        waiting?.hello.cancel()
        if let waiting, waiting.process.isRunning { return waiting.process }
        return try start()
    }

    private func start() throws -> ClaudeProcess {
        guard let program = program() else {
            throw DriverError.missing("Claude Code is not installed. Get it at claude.com/claude-code and sign in.")
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try ClaudeProcess(program, arguments, in: folder)
        } catch {
            throw DriverError.failed("Claude Code could not be started. \(error.localizedDescription)")
        }
    }

    /// An app that was opened from the Finder does not know the PATH of the person's shell. So this looks where the
    /// installers put the program, and asks the shell only when it is not there.
    public static func find() -> URL? {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
            .map { URL(filePath: "\($0)/claude") }.first { FileManager.default.isExecutableFile(atPath: $0.path) } ?? fromShell
    }

    /// Asked only once, because a shell can take a second to start.
    private static let fromShell = find(with: Shell.ofThisPerson)

    /// `which` is a program of its own and knows no aliases.
    static func find(with shell: String) -> URL? { Shell.ask("/usr/bin/which claude", of: shell).map { URL(filePath: $0) } }
}
