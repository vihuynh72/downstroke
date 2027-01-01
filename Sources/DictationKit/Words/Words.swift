import AppKit

/// The names and words this person uses, one on each line of a text file that they can read and change. Behind a colon stands how
/// a name was written wrong before: "Claude: clock, clot".
public struct Words: Sendable {
    public var file: URL

    public init(file: URL = .applicationSupportDirectory.appending(path: "openwhisper/words.txt")) { self.file = file }

    /// Without the wrong spellings.
    public var all: [String] { (lines ?? []).compactMap { Self.parsed($0)?.name } }

    /// Finds them in a text by their sound, and also the names that stand on the screen right now.
    public func alikes(onScreen: [String] = []) -> SoundAlikes {
        let words = (lines ?? []).compactMap(Self.parsed)
        return SoundAlikes(words.map(\.name), onScreen: onScreen, misheard: Dictionary(words.map { ($0.name, $0.misheard) }, uniquingKeysWith: +)) {
            NSSpellChecker.shared.checkSpelling(of: $0, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }

    public func forget(_ name: String) {
        guard let lines else { return }
        write(lines.filter { Self.parsed($0)?.name != name })
    }

    /// What is there already changes nothing.
    public func learn(_ name: String, misheard: String? = nil) {
        // An app may put the list into what it asks a model, so nothing that reads like an order may get in.
        func isFit(_ text: String) -> Bool {
            text.count <= 40 && text.split(separator: " ").count <= 4 && text.allSatisfy { $0.isLetter || $0.isNumber || " -'.&+".contains($0) }
        }
        func isSame(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        guard isFit(name), var lines else { return }
        let words = lines.map(Self.parsed), spelling = misheard.flatMap { new in isFit(new) && !words.contains { isSame($0?.name ?? "", new) } ? new : nil }
        if let i = words.firstIndex(where: { isSame($0?.name ?? "", name) }), let word = words[i] {
            guard let spelling, !word.misheard.contains(where: { isSame($0, spelling) }) else { return }
            lines[i] = "\(word.name): \((word.misheard + [spelling]).joined(separator: ", "))"
        } else {
            while lines.last?.isEmpty == true { lines.removeLast() }
            lines.append(spelling.map { "\(name): \($0)" } ?? name)
        }
        write(lines)
    }

    /// Nil when there is a file that cannot be read. Nobody may write over that.
    private var lines: [String]? {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return (try? String(contentsOf: file, encoding: .utf8))?.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    private func write(_ lines: [String]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (lines + (lines.last?.isEmpty == false ? [""] : [])).joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static func parsed(_ line: String) -> (name: String, misheard: [String])? {
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts[0].isEmpty else { return nil }
        return (parts[0], parts.dropFirst().flatMap { $0.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }
}
