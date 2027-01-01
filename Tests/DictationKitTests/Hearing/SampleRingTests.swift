import CoreAudio
import Foundation
import Testing
@testable import DictationKit

@Suite struct SampleRingTests {
    /// Writes one piece the way the audio thread does, with `sound` on one of the channels.
    private func write(_ sound: [Float], on voice: Int = 0, of channels: Int = 1, to ring: SampleRing) {
        let list = AudioBufferList.allocate(maximumBuffers: channels)
        let size = sound.count * MemoryLayout<Float>.size
        for channel in 0..<channels {
            let samples = UnsafeMutablePointer<Float>.allocate(capacity: sound.count)
            samples.initialize(from: channel == voice ? sound : sound.map { _ in 0 }, count: sound.count)
            list[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(size), mData: samples)
        }
        ring.write(list.unsafePointer)
        list.forEach { $0.mData?.deallocate() }
        free(list.unsafeMutablePointer)
    }

    private func count(from first: Int, _ length: Int) -> [Float] { (first..<first + length).map(Float.init) }

    @Test(arguments: [(1, 0), (2, 1), (4, 2), (18, 17)]) func hearsAVoiceOnAnyChannel(channels: Int, voice: Int) {
        let ring = SampleRing()
        write([0.1, -0.2, 0.3], on: voice, of: channels, to: ring)
        #expect(ring.take() == [0.1, -0.2, 0.3])
        #expect(ring.take().isEmpty)
    }

    /// Some devices send a sample of each channel in turn.
    @Test func hearsChannelsThatComeInTurn() {
        let ring = SampleRing()
        var sound: [Float] = [0, 0.1, 0, 0, -0.2, 0, 0, 0.3, 0]
        sound.withUnsafeMutableBytes { bytes in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 3, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
            ring.write(&list)
        }
        #expect(ring.take() == [0.1, -0.2, 0.3])
    }

    @Test func whatDoesNotFitIsLostAndTheRestStaysInOrder() {
        let ring = SampleRing()
        for piece in 0..<140 { write(count(from: piece * 500, 500), to: ring) }
        #expect(ring.take() == count(from: 0, 65_536))
        write(count(from: 7, 500), to: ring)
        #expect(ring.take() == count(from: 7, 500))
    }

    @Test func aReaderAlongsideLosesAndRepeatsNothing() {
        let ring = SampleRing()
        for _ in 0..<10 {
            // No more than fits, so that nothing is lost when the reader gets no turn.
            Thread { for piece in 0..<120 { write(count(from: piece * 500, 500), to: ring) } }.start()
            var sound: [Float] = []
            // Without an end to the wait, a ring that loses something would keep the test going for ever.
            let start = ContinuousClock.now
            while sound.count < 60_000, start.duration(to: .now) < .seconds(5) { sound += ring.take() }
            guard sound == count(from: 0, 60_000) else { Issue.record("\(sound.count) samples came"); return }
        }
    }
}
