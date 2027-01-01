import Foundation

/// The names and words this person uses, one on each line of a text file that they can read and change. Behind a colon stands how
/// a name was written wrong before: "Claude: clot, clock?". What has a question mark happened only once, and does not count yet.
public struct Words: Sendable {
    public var file: URL

    public init(file: URL = .applicationSupportDirectory.appending(path: "openwhisper/words.txt")) { self.file = file }

    /// Without the wrong spellings.
    public var all: [String] { (lines ?? []).compactMap { Self.parsed($0)?.name } }

    /// Each name with the spellings that it was mistaken for. Those that happened only once do not count yet.
    public var spellings: [(name: String, misheard: [String], once: [String])] { (lines ?? []).compactMap(Self.parsed) }

    /// Finds them in a text by their sound, and also the names that stand on the screen right now.
    public func alikes(onScreen: [String] = []) -> SoundAlikes {
        let words = (lines ?? []).compactMap(Self.parsed)
        return SoundAlikes(words.map(\.name), onScreen: onScreen, misheard: Dictionary(words.map { ($0.name, $0.misheard) }, uniquingKeysWith: +)) { Fit.isKnown($0) }
    }

    public func forget(_ name: String) {
        guard let lines else { return }
        write(lines.filter { Self.parsed($0)?.name != name })
    }

    /// An app may put the list into what it asks a model, so nothing that reads like an order may get in.
    public static func isFit(_ name: String) -> Bool {
        name.count <= 40 && name.split(separator: " ").count <= 4 && name.allSatisfy { $0.isLetter || $0.isNumber || " -'.&+".contains($0) }
    }

    /// What is there already changes nothing. A spelling that is not sure counts once it is learned for the second time.
    public func learn(_ name: String, misheard: String? = nil, isSure: Bool = true) {
        func isSame(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        guard Self.isFit(name), var lines else { return }
        let words = lines.map(Self.parsed), spelling = misheard.flatMap { new in Self.isFit(new) && !words.contains { isSame($0?.name ?? "", new) } ? new : nil }
        if let i = words.firstIndex(where: { isSame($0?.name ?? "", name) }), let word = words[i] {
            guard let spelling, !word.misheard.contains(where: { isSame($0, spelling) }) else { return }
            let isSecond = word.once.contains { isSame($0, spelling) }
            let once = word.once.filter { !isSame($0, spelling) } + (isSure || isSecond ? [] : [spelling]), misheard = word.misheard + (isSure || isSecond ? [spelling] : [])
            lines[i] = "\(word.name): \((misheard + once.map { "\($0)?" }).joined(separator: ", "))"
        } else {
            while lines.last?.isEmpty == true { lines.removeLast() }
            lines.append(spelling.map { "\(name): \($0)\(isSure ? "" : "?")" } ?? name)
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

    private static func parsed(_ line: String) -> (name: String, misheard: [String], once: [String])? {
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts[0].isEmpty else { return nil }
        let spellings = parts.dropFirst().flatMap { $0.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (parts[0], spellings.filter { !$0.hasSuffix("?") }, spellings.filter { $0.hasSuffix("?") }.map { String($0.dropLast()) })
    }
}
