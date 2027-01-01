import Accelerate
import AVFoundation
import Observation
import SwiftUI

/// What somebody has said, to be heard again.
@MainActor @Observable
final class Sound {
    /// It is cut into so many pieces of the same length.
    nonisolated static let pieces = 36

    /// How loud each piece is, from 0 to 1. Nil where nobody speaks.
    private(set) var strokes: [Double?] = []
    private(set) var isPlaying = false
    let seconds: Double
    // AVAudioPlayer does not play the Opus files that were brought along.
    private let player: AVPlayer
    @ObservationIgnored private var playing: Task<Void, Error>?

    init?(_ url: URL) {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        seconds = Double(file.length) / file.processingFormat.sampleRate
        player = AVPlayer(url: url)
        Task { strokes = await Task.detached { Self.strokes(of: url) }.value }
    }

    /// How far it is, from 0 to 1.
    var way: Double { min(1, player.currentTime().seconds / seconds) }

    func toggle() {
        guard isPlaying else { return play(from: way) }
        player.pause()
        playing?.cancel()
        isPlaying = false
    }

    func go(to way: Double) {
        player.seek(to: CMTime(seconds: way * seconds, preferredTimescale: 1_000), toleranceBefore: .zero, toleranceAfter: .zero)
        play(from: way)
    }

    private func play(from way: Double) {
        player.play()
        isPlaying = true
        playing?.cancel()
        playing = Task {
            // A little longer, because it does not begin at once.
            try await Task.sleep(for: .seconds(seconds * (1 - way) + 0.2))
            stop()
        }
    }

    func stop() {
        playing?.cancel()
        player.pause()
        player.seek(to: .zero)
        isPlaying = false
    }

    nonisolated static func strokes(of url: URL) -> [Double?] {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length / Int64(pieces) + 1)) else { return [] }
        var loud: [Float] = []
        while loud.count < pieces, (try? file.read(into: buffer)) != nil, buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] {
            loud.append(vDSP.rootMeanSquare(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))))
        }
        let most = loud.max() ?? 0
        return loud.map { $0 > most * 0.12 ? Double($0 / most) : nil }
    }
}

/// It looks as it did in the bar, strokes without letters, and the cursor runs through them while it plays. A click plays from there.
struct SoundView: View {
    let sound: Sound
    private static let pitch = 5.0, width = Double(Sound.pieces) * pitch

    var body: some View {
        HStack(spacing: 8) {
            Button(action: sound.toggle) {
                Image(systemName: sound.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 12))
                    .frame(width: 16, height: 28, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(sound.isPlaying ? "Pause" : "Play")
            TimelineView(.animation(paused: !sound.isPlaying)) { _ in
                Canvas { canvas, size in
                    let x = sound.way * size.width
                    for (i, stroke) in sound.strokes.enumerated() {
                        guard let stroke else { continue }
                        let place = Double(i) * Self.pitch, tall = 4 + 12 * stroke
                        draw(CGRect(x: place, y: size.height / 2 + 8 - tall, width: 2.5, height: tall), on: canvas, place < x ? Ink.ink : Ink.muted)
                    }
                    if x > 0 { draw(CGRect(x: x - 1, y: size.height / 2 - 9, width: 2, height: 18), on: canvas, Ink.ink) }
                }
            }
            .frame(width: Self.width, height: 28).contentShape(.rect)
            .onTapGesture { sound.go(to: $0.x / Self.width) }
            .accessibilityHidden(true)
            Text(Duration.seconds(sound.seconds), format: .time(pattern: .minuteSecond)).font(Ink.number).foregroundStyle(Ink.muted)
        }
    }

    private func draw(_ rect: CGRect, on canvas: GraphicsContext, _ color: Color) {
        canvas.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
    }
}
