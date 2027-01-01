import CryptoKit
import Foundation

extension Archive {
    /// Takes over the history of Willow Voice from its folder, which is only read. Every dictation with a text comes along,
    /// with its sound and, where it can be told apart, the text as it was corrected. What is here already is not added again.
    /// Returns how many were added. `progress` hears how many of the files have been looked at.
    @discardableResult
    public func bringAlong(from willow: URL, progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }) async throws -> Int {
        let files = FileManager.default
        let transcripts = try files.contentsOfDirectory(at: willow.appending(path: "Transcripts"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        var here = Set(loaded().map(\.dictation.id))
        var added = 0
        for (done, file) in transcripts.enumerated() {
            defer { progress(done + 1, transcripts.count) }
            // A dictation that is made while this runs must not wait for all of it.
            await Task.yield()
            guard let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(Willow.self, from: data),
                  old.status != "cancelled" else { continue }
            guard let said = old.text, !said.isEmpty else { continue }
            let text = old.afterEdit.flatMap { Self.correction(of: said, in: $0) } ?? said
            let name = file.deletingPathExtension().lastPathComponent
            let id = UUID(uuidString: old.id ?? name) ?? Self.id(for: name)
            let date = old.date.map(Date.init(timeIntervalSinceReferenceDate:))
                ?? (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now

            // The sound first: if this stops in between, the next run finds the text missing and does both.
            let named = old.audioURL.flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
            let places = [named, named.map { willow.appending(path: "Recordings/\($0.lastPathComponent)") },
                          willow.appending(path: "Recordings/\(name).opus")]
            if let sound = places.compactMap({ $0 }).first(where: { files.fileExists(atPath: $0.path) }) {
                let copy = try directory("sounds/\(Self.month(date))").appending(path: "\(id.uuidString).opus")
                if !files.fileExists(atPath: copy.path) { try? files.copyItem(at: sound, to: copy) }
            }
            guard here.insert(id).inserted else { continue }
            try add(Dictation(id: id, date: date, seconds: old.recordingDuration ?? 0, heard: said, text: text,
                              app: old.appContext?.application?.name ?? "", bundle: old.appContext?.application?.bundle_id ?? "",
                              window: old.appContext?.window?.title ?? ""))
            added += 1
        }
        return added
    }

    /// Willow's `afterEdit` is often the whole text field. This is the stretch of it that is surely the dictation with
    /// its corrections, or nil, so that no word gets in which was neither said nor put in the place of a said one.
    static func correction(of said: String, in field: String) -> String? {
        func plain(_ word: Substring) -> String {
            word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        }
        let old = said.split(whereSeparator: \.isWhitespace).map(plain).filter { !$0.isEmpty }
        let places = field.split(whereSeparator: \.isWhitespace).filter { !plain($0).isEmpty }
        let new = places.map(plain), n = old.count, m = new.count
        // shortcut: a very long dictation in a very long field keeps its first text; align in blocks if that matters.
        guard n > 0, m > 0, n * m <= 4_000_000 else { return nil }

        // cost[i][j]: the fewest changes from the first i words that were said to a stretch of the field that ends at j.
        var cost = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        for i in 1...n {
            cost[i][0] = Int32(i)
            for j in 1...m {
                let pair = cost[i - 1][j - 1] + (old[i - 1] == new[j - 1] ? 0 : 1)
                cost[i][j] = min(pair, cost[i - 1][j] + 1, cost[i][j - 1] + 1)
            }
        }
        let least = cost[n].min()!
        guard least <= max(1, n / 4) else { return nil }

        for end in 1...m where cost[n][end] == least {
            // The way back: = the same word, r one replaced, + one more, - one missing.
            var i = n, j = end, way = ""
            while i > 0 {
                let equal = j > 0 && old[i - 1] == new[j - 1]
                if j > 0, cost[i][j] == cost[i - 1][j - 1] + (equal ? 0 : 1) {
                    (i, j, way) = (i - 1, j - 1, (equal ? "=" : "r") + way)
                } else if cost[i][j] == cost[i - 1][j] + 1 {
                    (i, way) = (i - 1, "-" + way)
                } else {
                    (j, way) = (j - 1, "+" + way)
                }
            }
            // At either end a replaced word cannot be told from the words around it, unless the field ends there.
            guard way.first == "=" || (way.first == "r" && j == 0), way.last == "=" || (way.last == "r" && end == m) else { continue }
            // One more word beside a replaced one is a word split in two. Anywhere else it was typed in.
            let steps = Array(way)
            let typed = steps.indices.contains { steps[$0] == "+" && !steps[max($0 - 1, 0)...min($0 + 1, steps.count - 1)].contains("r") }
            let rewritten = way.split(whereSeparator: { "=-".contains($0) }).contains { $0.count > 3 }
            let same = steps.count { $0 == "=" }
            guard !typed, !rewritten, same > 0, same * 2 >= n, abs(end - j - n) <= max(1, n / 10) else { continue }
            return String(field[places[j].startIndex..<places[end - 1].endIndex])
        }
        return nil
    }

    /// For a name that is no UUID: one that is the same at every run.
    private static func id(for name: String) -> UUID {
        SHA256.hash(data: Data(name.utf8)).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

/// One file in Willow's `Transcripts`. Everything may be missing.
private struct Willow: Decodable {
    struct Context: Decodable {
        struct Application: Decodable { var name, bundle_id: String? }
        struct Window: Decodable { var title: String? }
        var application: Application?
        var window: Window?
    }
    var id, text, audioURL, status, afterEdit: String?
    var recordingDuration, date: Double?
    var appContext: Context?
}
