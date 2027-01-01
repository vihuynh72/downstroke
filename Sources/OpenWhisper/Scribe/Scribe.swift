import DictationKit
import Foundation

/// Writes what somebody asks for while they hold the key. It only makes the text. Where that goes is up to the app.
@MainActor
final class Scribe {
    private let claude: any DriverSource
    private let patience: Duration
    private let small: @Sendable (ScribeJob) async -> ScribeAnswer?
    /// The last question, its answer and when that came.
    private var answered: (question: String, answer: String, time: ContinuousClock.Instant)?
    /// How long somebody can still mean the last text or the last answer, when they say "shorter".
    private static let moment = Duration.seconds(300)

    /// `patience` is how long Claude may take for the first word, and from one piece of the text to the next. After that `small` writes.
    init(claude: any DriverSource = ClaudePlan(model: "claude-sonnet-5-6", effort: "low", system: ScribeJob.rules,
                                               folder: .applicationSupportDirectory.appending(path: "openwhisper/claude")),
         patience: Duration = .seconds(6), small: @escaping @Sendable (ScribeJob) async -> ScribeAnswer? = { await SmallScribe.run($0) }) {
        (self.claude, self.patience, self.small) = (claude, patience, small)
    }

    /// Gets ready. Best called as soon as the key goes down, and harmless when it already is.
    func warmUp() { Task { await claude.warmUp() } }

    /// Makes a text of what was said. `job` is what stood there, and `last` what was written there before. Cancel its task to throw the
    /// order away.
    func run(_ said: String, with job: ScribeJob, last: (text: String, age: Duration)?) async throws -> ScribeAnswer {
        var job = job
        job.said = said
        let age = min(last?.age ?? Self.moment, Self.moment)
        if let last, age < Self.moment { job.last = last.text }
        // Whoever has written something since then no longer thinks about the answer.
        if let answered, answered.time.duration(to: .now) < age { job.answered = (answered.question, answered.answer) }
        let answer = try await run(job)
        answered = answer.kind == .answer ? (said, answer.text, .now) : nil
        return answer
    }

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
