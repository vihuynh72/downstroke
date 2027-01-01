import DictationKit
import Foundation

/// Writes what somebody asks for while they hold the key. It only makes the text. Where that goes is up to the app.
@MainActor
final class Scribe {
    private let claude: any DriverSource
    private let patience: Duration
    private let small: @Sendable (ScribeJob) async -> ScribeAnswer?

    /// `patience` is how long Claude may take for the first word, and from one piece of the text to the next. After that `small` writes.
    init(claude: any DriverSource = ClaudePlan(model: "claude-sonnet-5-6", effort: "low", system: ScribeJob.rules,
                                               folder: .applicationSupportDirectory.appending(path: "openwhisper/claude")),
         patience: Duration = .seconds(6), small: @escaping @Sendable (ScribeJob) async -> ScribeAnswer? = { await SmallScribe.run($0) }) {
        (self.claude, self.patience, self.small) = (claude, patience, small)
    }

    /// Gets ready. Best called as soon as the key goes down, and harmless when it already is.
    func warmUp() { Task { await claude.warmUp() } }

    /// Cancel its task to throw the order away.
    func run(_ job: ScribeJob) async throws -> ScribeAnswer {
        do {
            guard let answer = ScribeAnswer(try await text(for: job), to: job) else { throw DriverError.failed("Claude wrote nothing. Try again.") }
            return answer
        } catch let trouble as DriverError {
            let answer = await small(job)
            try Task.checkCancellation()
            guard var answer else { throw trouble }
            answer.trouble = "The small model wrote this, because \(Self.reason(trouble))"
            return answer
        }
    }

    /// Without any advice, for whoever tries again gets the text twice.
    private static func reason(_ trouble: DriverError) -> String {
        if case .limit = trouble { return "your Claude plan is used up" }
        return String(trouble.localizedDescription.prefix { !".:".contains($0) })
    }

    private func text(for job: ScribeJob) async throws -> String {
        let driver = try await claude.next()
        defer { driver.end() }
        func watch() -> Task<Void, Never> {
            Task { [patience] in if (try? await Task.sleep(for: patience)) != nil { driver.end() } }
        }
        var text = "", watcher = watch()
        defer { watcher.cancel() }
        // Somebody can have thrown the order away meanwhile, and then nothing of their window may leave the Mac.
        try Task.checkCancellation()
        do {
            for try await piece in driver.look(job.message(), picture: nil) {
                text += piece
                watcher.cancel()
                watcher = watch()
            }
            // For a task that was cancelled the pieces just end, in the middle of the text.
            try Task.checkCancellation()
        } catch is CancellationError where !Task.isCancelled {
            throw DriverError.failed("Claude took too long. Try again.")
        }
        return text
    }
}
