import Accelerate

/// How loud the last five seconds were, and with that for how long nobody has spoken.
struct Loudness {
    /// It measures a fiftieth of a second at a time.
    private static let frame = VoiceMeter.sampleRate / 50, kept = 5 * 50

    private var pending: [Float] = []
    /// In dB, the newest last.
    private var levels: [Float] = []

    private var silentFrames = 0
    /// Whether somebody has spoken in the samples that came last.
    private(set) var isVoice = false

    mutating func hear(_ samples: [Float]) {
        pending += samples
        var used = 0
        while pending.count - used >= Self.frame {
            levels.append(10 * log10(vDSP.meanSquare(pending[used..<used + Self.frame]) + 1e-10))
            used += Self.frame
        }
        pending.removeFirst(used)
        levels.removeFirst(max(0, levels.count - Self.kept))
        guard used > 0 else { return }
        // What is hardly louder than the quietest moments is no voice, nor what is far below the voice, which goes on sounding in
        // an empty room.
        let sorted = levels.sorted(), limit = max(sorted[sorted.count / 10] + 6, sorted[sorted.count * 9 / 10] - 30)
        let silent = levels.reversed().prefix { $0 < limit }.count
        isVoice = silent < min(silentFrames + used / Self.frame, levels.count)
        silentFrames = silent
    }

    /// The seconds since the last moment that was a voice.
    var silence: Double { Double(silentFrames) / 50 }

    /// How many samples ago it was quietest, for a tenth of a second.
    var quietest: Int {
        let tenths = levels.indices.dropLast(4).map { levels[$0..<$0 + 5].max()! }
        let place = tenths.indices.min { tenths[$0] < tenths[$1] } ?? 0
        return (levels.count - place) * Self.frame - Self.frame * 5 / 2 + pending.count
    }
}
