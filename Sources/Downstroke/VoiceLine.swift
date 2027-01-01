/// What somebody says as a line of writing without letters: a stroke for every moment in which they speak, and one gap for a pause,
/// however long it is. So the line only goes on while there is a voice, and whoever looks at it knows whether they are heard.
struct VoiceLine: Equatable {
    /// How often a second it has to be told how loud it is.
    static let rate = 12.0
    /// What fits into the bar.
    static let longest = 26
    private static let quiet = 0.08

    /// From 0 to 1, the newest last. Nil is a gap between two words.
    private(set) var strokes: [Double?] = []
    private var silence = 0

    /// Whether nobody speaks at this moment.
    var isWaiting: Bool { silence > 1 }

    mutating func add(_ level: Double) {
        silence = level < Self.quiet ? silence + 1 : 0
        // One quiet moment is part of a word.
        if silence == 0 { strokes.append(min(level, 1)) } else if silence == 2, strokes.last != nil { strokes.append(nil) }
        if strokes.count > Self.longest { strokes.removeFirst(strokes.count - Self.longest) }
    }
}
