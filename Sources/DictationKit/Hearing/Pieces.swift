/// Finds the places where a long dictation is cut while it is still going on, so that it can be read piece by piece.
struct Cutter {
    /// In samples. In short pieces more is misheard, and the model takes no more than 35 seconds at a time.
    private static let shortest = 20 * VoiceMeter.sampleRate, longest = 30 * VoiceMeter.sampleRate

    private(set) var loudness = Loudness()
    /// Where the last cut is, and how much has been heard in all.
    private var start = 0, end = 0
    /// Whether anybody has spoken since the last cut.
    private(set) var hasVoice = false

    /// Takes the next samples. When there is a good place for a cut, it returns where that is, counted from the beginning.
    mutating func hear(_ samples: [Float]) -> Int? {
        loudness.hear(samples)
        end += samples.count
        let length = end - start, silence = loudness.silence
        if loudness.isVoice { hasVoice = true }
        var cut: Int?
        if length >= Self.shortest, hasVoice, silence >= (length < Self.longest ? 0.5 : 0.2) {
            cut = end - Int(silence / 2 * Double(VoiceMeter.sampleRate))
        } else if length >= Self.longest {
            cut = end - loudness.quietest
        }
        if let cut { (start, hasVoice) = (cut, false) }
        return cut
    }
}

/// Puts the texts of two pieces together. The model ends each of them like a sentence, although most pauses are in the middle of
/// one. So what stands between them comes from `across`, the text of a few seconds on both sides of the cut.
func joined(_ first: String, _ second: String, across: String) -> String {
    var before = first.split(separator: " ").map(String.init), after = second.split(separator: " ").map(String.init)
    let words = across.split(separator: " ").map(String.init), plain = words.map(letters)
    let left = before.suffix(3).map(letters), right = after.prefix(3).map(letters)
    // Where the words on both sides fit best. It may have heard some of them in another way.
    let places = (0...words.count).map { place in
        (place, left: plain[..<place].suffix(3).difference(from: left).count, right: plain[place...].prefix(3).difference(from: right).count)
    }
    if let (place, l, r) = places.min(by: { $0.left + $0.right < $1.left + $1.right }), l == 0 || r == 0 || l + r <= 4,
       0 < place, place < words.count, !left.isEmpty, !right.isEmpty {
        let last = before.count - 1, word = bare(words[place - 1]), signs = words[place - 1].dropFirst(word.count)
        before[last] = left.last == plain[place - 1] ? word : bare(before[last])
        before[last] += signs.hasPrefix("..") ? "" : signs
        if words[place].first!.isLowercase, letters(after[0]) != "i", !after[0].hasPrefix("I'") {
            after[0] = after[0].prefix(1).lowercased() + after[0].dropFirst()
        }
    }
    return (before + after).joined(separator: " ")
}

private func letters(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }

/// The word without the signs behind it.
private func bare(_ word: String) -> String { String(word.reversed().drop { ".,;:?!".contains($0) }.reversed()) }
