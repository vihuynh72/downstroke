import Accelerate

/// How loud the last five seconds were, and with that for how long nobody has spoken.
struct Loudness {
    /// It measures a fiftieth of a second at a time.
    private static let frame = VoiceMeter.sampleRate / 50, kept = 5 * 50

    private var pending: [Float] = []
    /// In dB, the newest last.
    private var levels: [Float] = []

    mutating func hear(_ samples: [Float]) {
        pending += samples
        var used = 0
        while pending.count - used >= Self.frame {
            levels.append(10 * log10(vDSP.meanSquare(pending[used..<used + Self.frame]) + 1e-10))
            used += Self.frame
        }
        pending.removeFirst(used)
        levels.removeFirst(max(0, levels.count - Self.kept))
    }

    /// The seconds since the last moment that was a voice. What is hardly louder than the quietest moments is none, nor what is far
    /// below the voice, which goes on sounding in an empty room.
    var silence: Double {
        guard !levels.isEmpty else { return 0 }
        let sorted = levels.sorted(), limit = max(sorted[sorted.count / 10] + 6, sorted[sorted.count * 9 / 10] - 30)
        return Double(levels.reversed().prefix { $0 < limit }.count) / 50
    }
}
