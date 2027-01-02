import AVFoundation

/// The sounds that macOS has for a microphone that goes on and off, so that nobody has to look at the bar. They are short and low, and
/// people know them.
@MainActor
final class Chime {
    /// Whether the person wants it.
    static let setting = "chimes"
    static func isWanted(in defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: setting) as? Bool ?? true }

    /// Without one of them, in some later macOS, there is a quiet pop.
    nonisolated static let begin = file("mic_unmute"), end = file("mic_mute")

    private let up = try? AVAudioPlayer(contentsOf: Chime.begin), down = try? AVAudioPlayer(contentsOf: Chime.end)

    /// Loads both, so that the first one is not late either.
    init() {
        for player in [up, down] {
            player?.volume = 0.6
            player?.prepareToPlay()
        }
    }

    func play(isBeginning: Bool) {
        guard let player = isBeginning ? up : down else { return }
        player.currentTime = 0
        player.play()
    }

    private nonisolated static func file(_ name: String) -> URL {
        let file = URL(filePath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/\(name).caf")
        return FileManager.default.fileExists(atPath: file.path) ? file : URL(filePath: "/System/Library/Sounds/Pop.aiff")
    }
}
