/// Notices the names that somebody puts right by hand in a dictated text, for the keyboard of the iPhone. `Learner` does that on the Mac,
/// where the whole field can be read at any time. A keyboard sees only what stands around the cursor, so it says what stands there after
/// each change that was made with it, and when somebody has gone on.
public struct HandFix {
    /// Their names from every file, and what finds them in a text.
    public typealias Names = (all: [String], alikes: SoundAlikes)

    private var written = "", stands = "", isDeleted = false

    public init() {}

    public static func names(in files: [Words], isKnown: @escaping @Sendable (String) -> Bool = { Fit.isKnown($0) }) -> Names {
        let spellings = files.flatMap(\.spellings)
        var seen: Set<String> = []
        let all = spellings.map(\.name).filter { seen.insert($0).inserted }
        return (all, SoundAlikes(all, misheard: Dictionary(spellings.map { ($0.name, $0.misheard) }, uniquingKeysWith: +), isKnown: isKnown))
    }

    public mutating func wrote(_ text: String) { (written, stands, isDeleted) = (text, "", false) }

    public mutating func changed(to now: String) {
        if !now.isEmpty { stands = now }
        isDeleted = now.isEmpty
    }

    /// Keeps in `words` what was put right, once for each text. Nil when that is nothing, otherwise the names that are new.
    public mutating func goOn(_ known: Names, into words: Words) -> [String]? {
        guard !written.isEmpty, !stands.isEmpty else { return nil }
        let stands = stands
        var found = known.alikes.learned(from: written, to: stands)
        // Of a long text iOS may show only one sentence.
        if found.isEmpty {
            found = written.split { ".?!\n".contains($0) }.lazy.map { known.alikes.learned(from: String($0), to: stands) }.first { !$0.isEmpty } ?? []
        }
        guard !found.isEmpty else { return nil }
        written = ""
        for correction in found { words.learn(correction.name, misheard: correction.misheard, isSure: correction.isSure) }
        let kept = words.all
        return found.map(\.name).filter { kept.contains($0) && !known.all.contains($0) }
    }

    /// The field is empty, mostly because the text was sent. After somebody has deleted it themselves, they may well write it again.
    public mutating func emptied(_ known: Names, into words: Words) -> [String]? {
        guard !isDeleted else { return nil }
        defer { written = "" }
        return goOn(known, into: words)
    }
}
