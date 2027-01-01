import DictationKit

/// How a long sound is cut for a model that hears only so much at once.
enum Cut {
    static let second = VoiceMeter.sampleRate
    /// What the model was made for. It still manages a minute, but of a minute and a half it leaves out whole sentences.
    static let longest = 35 * second

    /// Pieces of about the same length, because a short one is understood worse. Each ends where it is quietest nearby.
    static func pieces(of sound: [Float]) -> [Range<Int>] {
        guard sound.count > longest else { return [0..<sound.count] }
        let count = (sound.count - 1) / (longest - 5 * second) + 1, tenth = second / 10
        let cuts = (1..<count).map { index in
            let middle = sound.count * index / count
            let quietest = stride(from: middle - 25 * tenth, to: middle + 25 * tenth, by: tenth).min { loudness(at: $0) < loudness(at: $1) }!
            return quietest + tenth / 2
        }
        func loudness(at start: Int) -> Float { sound[start..<start + tenth].reduce(0) { $0 + $1 * $1 } }
        return zip([0] + cuts, cuts + [sound.count]).map { $0..<$1 }
    }
}
