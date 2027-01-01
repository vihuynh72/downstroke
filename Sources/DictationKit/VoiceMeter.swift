import Foundation
import Synchronization

/// How loud the voice is, for a display that moves while somebody talks. Any thread may feed it and read it.
public final class VoiceMeter: Sendable {
    /// Samples a second, everywhere in this package.
    public static let sampleRate = 16_000

    private let trace = Mutex(Trace())

    public init() {}

    /// Takes the next samples at 16 kHz, and when the last of them was heard, in seconds since the reference date.
    public func hear(_ samples: [Float], at time: Double) {
        trace.withLock { $0.hear(samples, at: time) }
    }

    /// From 0 in a quiet room to 1 for a loud voice, at any time in the last two seconds. What it says about a moment
    /// that has passed never changes, so a display can show the past as well.
    public func level(at time: Double) -> Double {
        trace.withLock { $0.level(at: time) }
    }
}

private struct Trace {
    /// It measures 10 ms at a time.
    private static let slice = 0.01
    private static let samples = VoiceMeter.sampleRate / 100
    private static let kept = 2.0
    /// How much of the way to a lower level it goes in one slice. A higher one it follows five times as fast.
    private static let fall = 0.1

    private var points = [(time: 0.0, level: 0.0)]
    private var pending: [Float] = []
    /// Room noise in dB: it follows a drop at once and a rise slowly.
    private var floor = -60.0

    /// Every sound is shown for as long as it lasted, after the one before it. So when sound comes in lumps, the
    /// level still moves evenly, one lump behind.
    mutating func hear(_ samples: [Float], at time: Double) {
        // The clock of the Mac can be set back.
        if points[points.count - 1].time > time + Self.kept { points = [(time, 0)] }
        var end = max(points[points.count - 1].time, time - Self.kept)
        // While nothing came the level fell, and that stays as it was.
        while end < time {
            end = min(end + Self.slice, time)
            points.append((end, level(at: end)))
        }
        // After a late lump it is further behind than it has to be, and catches up little by little.
        end -= min((end - time) / 50, Self.slice / 2)
        pending += samples
        while pending.count >= Self.samples {
            let last = points[points.count - 1].level, loud = loudness(of: pending.prefix(Self.samples))
            end += Self.slice
            points.append((end, last + (loud - last) * (loud > last ? 5 * Self.fall : Self.fall)))
            pending.removeFirst(Self.samples)
        }
        points.removeAll { $0.time < time - Self.kept }
    }

    func level(at time: Double) -> Double {
        guard let i = points.lastIndex(where: { $0.time <= time }) else { return 0 }
        let (start, level) = points[i]
        // After the last sound it goes on falling.
        guard i + 1 < points.count else { return level * pow(1 - Self.fall, (time - start) / Self.slice) }
        let next = points[i + 1]
        return level + (next.level - level) * (time - start) / (next.time - start)
    }

    /// Where the sound lies between the noise of the room and a loud voice, from 0 to 1.
    private mutating func loudness(of samples: ArraySlice<Float>) -> Double {
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        let level = 10 * log10(Double(power) + 1e-10)
        floor = max(-60, min(level, floor + 0.06))
        let quiet = floor + 6, loud = max(-20, quiet + 10)
        return max(0, min(1, (level - quiet) / (loud - quiet)))
    }
}
