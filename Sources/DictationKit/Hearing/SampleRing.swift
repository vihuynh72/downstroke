import Accelerate
import CoreAudio
import Synchronization

/// Carries sound from the audio thread, which may never wait, to one reader.
final class SampleRing: @unchecked Sendable {
    /// More than a second at 48 kHz.
    private let size = 1 << 16
    private let samples: UnsafeMutablePointer<Float>
    // Both only ever grow. The writer alone moves `written`, and the reader alone moves `taken`.
    private let written = Atomic(0)
    private let taken = Atomic(0)

    init() {
        samples = .allocate(capacity: size)
        samples.initialize(repeating: 0, count: size)
    }

    deinit { samples.deallocate() }

    /// Adds all channels up, because an audio interface has many, with a voice on only one of them. They come one after the
    /// other, or a sample of each in turn.
    /// What does not fit is lost. The audio thread calls this, where nothing may lock or take memory, so there are
    /// only plain loops and C functions here: even a `for` loop can take memory.
    func write(_ sound: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: sound))
        guard buffers.count > 0, buffers[0].mNumberChannels > 0 else { return }
        let frames = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size / Int(buffers[0].mNumberChannels)
        let start = written.load(ordering: .relaxed)
        let count = min(frames, taken.load(ordering: .acquiring) + size - start)
        let place = start % size
        // The part up to the end of the ring, and the rest at its beginning.
        let first = min(count, size - place)
        vDSP_vclr(samples + place, 1, vDSP_Length(first))
        vDSP_vclr(samples, 1, vDSP_Length(count - first))
        var buffer = 0
        while buffer < buffers.count {
            let channels = Int(buffers[buffer].mNumberChannels)
            var channel = 0
            while channel < channels, let source = buffers[buffer].mData?.assumingMemoryBound(to: Float.self) {
                vDSP_vadd(source + channel, channels, samples + place, 1, samples + place, 1, vDSP_Length(first))
                vDSP_vadd(source + channel + first * channels, channels, samples, 1, samples, 1, vDSP_Length(count - first))
                channel += 1
            }
            buffer += 1
        }
        written.store(start + count, ordering: .releasing)
    }

    /// Everything that was written since the last call.
    func take() -> [Float] {
        let start = taken.load(ordering: .relaxed), end = written.load(ordering: .acquiring)
        let sound = (start..<end).map { samples[$0 % size] }
        taken.store(end, ordering: .releasing)
        return sound
    }
}
