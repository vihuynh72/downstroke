import CoreAudio
import Foundation

/// Mutes the loudspeakers while somebody talks, so that music or a film does not get into their text, and brings the sound back.
/// It also tells other apps that listen, so that they do not take what is dictated for themselves.
@MainActor
final class Hush {
    /// What it needs of an output device. Tests bring their own.
    struct Speakers {
        var current: () -> AudioDeviceID? = { Hush.output }
        /// Nil where a device cannot be muted, as with many displays.
        var isMuted: (AudioDeviceID) -> Bool? = { Hush.isMuted($0) }
        var mute: (AudioDeviceID, Bool) -> Void = { Hush.mute($0, $1) }
        /// "begin" or "end"
        var tell: (String) -> Void = {
            DistributedNotificationCenter.default().postNotificationName(.init("dev.vihuynh72.dictation.listening"), object: $0, deliverImmediately: true)
        }
    }

    /// Whether the person wants it.
    static let setting = "mutesOtherSound"
    /// The device it has muted stands here, so that the sound comes back after a crash too.
    private static let key = "mutedDevice"
    private let speakers: Speakers, defaults: UserDefaults

    init(speakers: Speakers = Speakers(), defaults: UserDefaults = .standard) {
        (self.speakers, self.defaults) = (speakers, defaults)
        end()
    }

    func begin() {
        speakers.tell("begin")
        guard defaults.object(forKey: Self.setting) as? Bool ?? true else { return }
        // Sound that the person has muted themselves stays muted afterwards.
        guard let device = speakers.current(), speakers.isMuted(device) == false else { return }
        defaults.set(Int(device), forKey: Self.key)
        speakers.mute(device, true)
    }

    func end() {
        speakers.tell("end")
        guard let device = defaults.object(forKey: Self.key) as? Int else { return }
        defaults.removeObject(forKey: Self.key)
        speakers.mute(AudioDeviceID(device), false)
    }

    private nonisolated static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private nonisolated static var output: AudioDeviceID? {
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var place = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private nonisolated static func isMuted(_ device: AudioDeviceID) -> Bool? {
        var place = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), canChange = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &place, &canChange) == noErr, canChange.boolValue else { return nil }
        var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &place, 0, nil, &size, &value) == noErr ? value != 0 : nil
    }

    private nonisolated static func mute(_ device: AudioDeviceID, _ isMuted: Bool) {
        var place = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), value: UInt32 = isMuted ? 1 : 0
        AudioObjectSetPropertyData(device, &place, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}
