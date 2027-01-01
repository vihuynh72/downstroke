import AVFoundation

/// Two soft notes that go up when the app begins to listen, and down when it stops, so that nobody has to look at the bar.
@MainActor
final class Chime {
    /// Whether the person wants it.
    static let setting = "chimes"
    static func isWanted(in defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: setting) as? Bool ?? true }

    /// How long the notes can be heard over other sound.
    static let length = Duration.milliseconds(180)

    private let up = player([880, 1174.7]), down = player([1174.7, 880])

    /// Loads both, so that the first one is not late either.
    init() { for player in [up, down] { player?.prepareToPlay() } }

    func play(isBeginning: Bool) {
        guard let player = isBeginning ? up : down else { return }
        player.currentTime = 0
        player.play()
    }

    private static func player(_ notes: [Double]) -> AVAudioPlayer? { try? AVAudioPlayer(data: wave(notes)) }

    /// Each note swings like a small bell: there at once, without a click, and gone after a tenth of a second. Its peak is at an eighth
    /// of what is possible, like the sounds of macOS for a recording.
    nonisolated static func wave(_ notes: [Double], rate: Double = 44_100) -> Data {
        let gap = 0.07, samples = (0..<Int(0.35 * rate)).map { i -> Int16 in
            let sum = notes.enumerated().reduce(0.0) { sum, note in
                let time = Double(i) / rate - Double(note.offset) * gap
                guard time >= 0 else { return sum }
                let swing = sin(2 * .pi * note.element * time) + 0.15 * sin(4 * .pi * note.element * time)
                return sum + swing * min(1, time / 0.006) * exp(-time / 0.045)
            }
            return Int16(max(-1, min(1, 0.11 * sum)) * 32_767)
        }
        // A file with one channel of 16 bits.
        var file = Data("RIFF".utf8)
        func add(_ values: UInt32...) { for value in values { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } } }
        let size = UInt32(samples.count * 2)
        add(36 + size)
        file += Data("WAVEfmt ".utf8)
        add(16, 1 | 1 << 16, UInt32(rate), UInt32(rate) * 2, 2 | 16 << 16)
        file += Data("data".utf8)
        add(size)
        samples.withUnsafeBytes { file.append(contentsOf: $0) }
        return file
    }
}
