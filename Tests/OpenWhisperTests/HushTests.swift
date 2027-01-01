import CoreAudio
import Foundation
import Testing
@testable import OpenWhisper

@MainActor @Suite final class HushTests {
    /// Two devices: 1 can be muted, 2 cannot.
    private var current: AudioDeviceID = 1, muted: [AudioDeviceID: Bool] = [1: false], told: [String] = []
    private let defaults = UserDefaults(suiteName: "hush-\(UUID())")!

    private func hush() -> Hush {
        Hush(speakers: .init(current: { self.current }, isMuted: { self.muted[$0] }, mute: { self.muted[$0] = $1 }, tell: { self.told.append($0) }), defaults: defaults)
    }

    @Test func theSoundIsOffWhileSomebodyTalks() {
        let hush = hush()
        hush.begin()
        #expect(muted[1] == true)
        hush.end()
        #expect(muted[1] == false)
    }

    /// Also when the sound stays on.
    @Test func otherAppsHearWhenItBeginsAndEnds() {
        defaults.set(false, forKey: Hush.setting)
        let hush = hush()
        told = []
        hush.begin()
        hush.end()
        #expect(told == ["begin", "end"])
    }

    @Test func whoeverWantsMusicKeepsIt() {
        defaults.set(false, forKey: Hush.setting)
        hush().begin()
        #expect(muted[1] == false)
    }

    @Test func whatWasMutedBeforeStaysMuted() {
        muted[1] = true
        let hush = hush()
        hush.begin()
        hush.end()
        #expect(muted[1] == true)
    }

    @Test func aDeviceThatCannotBeMutedIsLeftAlone() {
        current = 2
        let hush = hush()
        hush.begin()
        hush.end()
        #expect(muted == [1: false])
    }

    /// Somebody can plug in headphones in the middle of a sentence.
    @Test func itBringsBackTheDeviceThatItHasMuted() {
        let hush = hush()
        hush.begin()
        current = 2
        hush.end()
        #expect(muted[1] == false)
    }

    @Test func theSoundComesBackAfterACrash() {
        hush().begin()
        #expect(muted[1] == true)
        _ = hush()
        #expect(muted[1] == false)
    }
}
