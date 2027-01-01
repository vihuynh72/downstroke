import Foundation

/// What programs need to know that are started from an app.
public enum Shell {
    public static var ofThisPerson: String { ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh" }

    /// The first line of what a shell answers after it has read the person's start-up files. Nil when nothing comes.
    public static func ask(_ line: String, of shell: String) -> String? {
        let answer = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: answer) }
        let process = Process()
        process.executableURL = URL(filePath: shell)
        // It answers into a file, because a pipe stays open for as long as anything runs that those files have started.
        process.arguments = ["-l", "-i", "-c", "\(line) > '\(answer.path)'"]
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // They can hang, and an interactive shell ignores a polite request to end.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        return (try? String(contentsOf: answer, encoding: .utf8))?.split(separator: "\n").first.map(String.init)
    }

    /// The variables of this app. Those of Claude Code and of the API stay out: with a key among them, the key would pay and
    /// not the plan.
    public static var withoutKeys: [String: String] {
        ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
    }
}
