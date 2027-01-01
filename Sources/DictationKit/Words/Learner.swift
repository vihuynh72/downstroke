import Foundation

/// Learns the names that somebody puts right by hand in what was written for them.
@MainActor
public final class Learner {
    /// Called for a name that is new on the list.
    public var onName: (String) -> Void = { _ in }

    private let words: Words, home: URL, step: Duration
    private(set) var watching: Task<Void, Never>?

    /// Tests have a home of their own, and less patience.
    public init(words: Words = Words(), home: URL = .homeDirectory, step: Duration = .seconds(1)) { (self.words, self.home, self.step) = (words, home, step) }

    /// Sees what becomes of a text, for three minutes or until the next one is written. `field` is what its field holds by now.
    public func watch(_ written: String, in field: @escaping @MainActor () async -> String?) {
        watching?.cancel()
        let start = Date.now
        watching = Task {
            var last = "", found: [SoundAlikes.Correction] = []
            for _ in 0..<180 {
                try? await Task.sleep(for: step)
                // It is empty once the text was sent, and what stood there before that counts.
                guard !Task.isCancelled, let now = await field(), !now.isEmpty else { break }
                // While somebody types, half a name stands there.
                if now == last {
                    let new = await corrections(from: written, to: now)
                    if !new.isEmpty { found = new }
                }
                last = now
            }
            if last.isEmpty {
                // A terminal does not say what stands in it, but Claude Code and Codex keep what was sent to them.
                if !Task.isCancelled { try? await Task.sleep(for: step * 180) }
                for prompt in SentPrompts.since(start, home: home) where found.isEmpty { found = await corrections(from: written, to: prompt) }
            }
            learn(found)
        }
    }

    /// Somebody has corrected an older text.
    public func learn(from written: String, to now: String) async { learn(await corrections(from: written, to: now)) }

    /// In a long text this takes a moment.
    private func corrections(from written: String, to now: String) async -> [SoundAlikes.Correction] {
        await Task.detached { [words] in words.alikes().learned(from: written, to: now) }.value
    }

    private func learn(_ corrections: [SoundAlikes.Correction]) {
        guard !corrections.isEmpty else { return }
        let before = Set(words.all)
        for correction in corrections { words.learn(correction.name, misheard: correction.misheard, isSure: correction.isSure) }
        Set(words.all).subtracting(before).sorted().forEach(onName)
    }
}

/// What somebody has sent to Claude Code and Codex. Both write it into a file, the newest at the end.
enum SentPrompts {
    static func since(_ date: Date, home: URL) -> [String] {
        [(".claude/history.jsonl", "display", "timestamp", 1000.0), (".codex/history.jsonl", "text", "ts", 1.0)].flatMap { path, text, time, second in
            guard let file = try? FileHandle(forReadingFrom: home.appending(path: path)), let end = try? file.seekToEnd() else { return [String]() }
            defer { try? file.close() }
            // The file holds years.
            try? file.seek(toOffset: end > 300_000 ? end - 300_000 : 0)
            return ((try? file.readToEnd()) ?? Data()).split(separator: UInt8(ascii: "\n")).compactMap { line in
                guard let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let sent = entry[time] as? Double,
                      sent / second >= date.timeIntervalSince1970 else { return nil }
                return entry[text] as? String
            }
        }
    }
}
