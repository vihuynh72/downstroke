import Foundation
import Testing
@testable import DictationKit

@Suite struct VoiceMeterTests {
    static let start = 820_000_000.0

    /// A steady tone, as loud as `decibels`.
    private func tone(_ decibels: Double, for seconds: Double) -> [Float] {
        let peak = pow(10, decibels / 20) * 2.0.squareRoot()
        return (0..<Int(seconds * 16_000)).map { Float(peak * sin(2 * .pi * 200 * Double($0) / 16_000)) }
    }

    /// Feeds `sound` as if live and reads the level every millisecond meanwhile. Each lump comes when its last sample
    /// was heard, or as many seconds after that as `late` says.
    private func play(_ sound: [Float], lump: Int = 160, late: [Double] = [0],
                      on meter: VoiceMeter = VoiceMeter()) -> [Double] {
        var lumps = 0
        return (0..<sound.count / 16).map { millisecond in
            let now = Double(millisecond) / 1000
            while (lumps + 1) * lump <= sound.count {
                let arrival = Double((lumps + 1) * lump) / 16_000 + late[lumps % late.count]
                guard arrival <= now else { break }
                meter.hear(Array(sound[lumps * lump..<(lumps + 1) * lump]), at: Self.start + arrival)
                lumps += 1
            }
            return meter.level(at: Self.start + now)
        }
    }

    @Test func goesFromAQuietRoomToALoudVoice() {
        func level(_ decibels: Double) -> Double { play(tone(-62, for: 0.5) + tone(decibels, for: 0.5)).last! }
        #expect(level(-62) == 0)
        #expect((0.4...0.6).contains(level(-38)))
        #expect((0.7...0.9).contains(level(-26)))
        #expect(level(-15) > 0.99)
    }

    @Test func getsUsedToASteadyNoise() {
        #expect(play(tone(-45, for: 3)).last! < 0.01)
    }

    @Test func fallsOffWhileTheQuietRoomIsHeard() {
        let levels = play(tone(-26, for: 0.5) + tone(-62, for: 0.5))
        #expect((0.2...0.5).contains(levels[600]))
        #expect(levels.last! < 0.01)
    }

    @Test func remembersTheLastTwoSeconds() {
        let meter = VoiceMeter()
        _ = play(tone(-26, for: 0.5) + tone(-62, for: 1.7), on: meter)
        #expect(meter.level(at: Self.start + 0.4) > 0.7)
    }

    @Test func unevenNoiseDoesNotShowAndALoudRoomDoesNotFillIt() {
        #expect(play((0..<300).flatMap { tone($0 % 2 == 0 ? -50 : -46, for: 0.01) }).last! < 0.01)
        #expect((0.3...0.8).contains(play(tone(-15, for: 9) + tone(-3, for: 0.2)).last!))
    }

    @Test func goesOnWhenTheClockIsSetBack() {
        let meter = VoiceMeter()
        meter.hear(tone(-26, for: 0.5), at: Self.start + 3600)
        #expect(play(tone(-62, for: 0.5) + tone(-26, for: 0.5), on: meter).last! > 0.7)
    }

    @Test func fallsOffWhenNoMoreSoundComes() {
        let meter = VoiceMeter()
        _ = play(tone(-26, for: 0.5), on: meter)
        let after = (0..<40).map { meter.level(at: Self.start + 0.52 + Double($0) / 60) }
        #expect(after[0] > 0.6)
        #expect(zip(after, after.dropFirst()).allSatisfy { $0 > $1 && $0 - $1 < 0.2 })
        #expect(after[20] < 0.05)
    }

    @Test(arguments: [[0], [0, 0.005, 0.015, 0.01]]) func movesTheSameWhenSoundComesInLumps(late: [Double]) {
        let sound = tone(-62, for: 0.5) + tone(-26, for: 0.3) + tone(-62, for: 0.1)
            + tone(-32, for: 0.3) + tone(-62, for: 0.6)
        let meter = VoiceMeter()
        let smooth = play(sound), lumpy = play(sound, lump: 1600, late: late, on: meter)
        // Only later, by one lump of 100 ms and by how late some of them are.
        let difference = (80...120).map { behind in
            zip(smooth.dropFirst(400), lumpy.dropFirst(400 + behind)).map { abs($0 - $1) }.max()!
        }.min()!
        #expect(difference < 0.05)
        #expect(zip(lumpy, lumpy.dropFirst()).dropFirst(400).allSatisfy { abs($0 - $1) < 0.05 })
        // A moment that was shown says the same ever after.
        #expect(lumpy.enumerated().allSatisfy { abs(meter.level(at: Self.start + Double($0) / 1000) - $1) < 0.01 })
    }

    @Test func remembersTwoSecondsAndABreakIsSilence() {
        let meter = VoiceMeter()
        _ = play(tone(-26, for: 0.5), on: meter)
        // Nothing at all comes for a second, and the voice stays where it was.
        meter.hear(tone(-62, for: 0.01), at: Self.start + 1.5)
        #expect(meter.level(at: Self.start + 0.4) > 0.7)
        #expect(meter.level(at: Self.start + 1.4) < 0.01)
        meter.hear(tone(-62, for: 0.01), at: Self.start + 2.9)
        #expect(meter.level(at: Self.start + 0.4) == 0)
    }

    @Test func catchesUpAfterAHoldUp() {
        let meter = VoiceMeter()
        meter.hear(tone(-62, for: 0.5), at: Self.start)
        for piece in 1...300 {
            meter.hear(tone(piece > 290 ? -26 : -62, for: 0.01), at: Self.start + Double(piece) / 100)
        }
        #expect(meter.level(at: Self.start + 3) > 0.7)
    }
}
