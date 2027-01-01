import CoreAudio
import Foundation
import IOKit

/// A microphone that is connected to this Mac.
public struct InputDevice: Equatable, Sendable {
    public let id: AudioObjectID
    /// Stays the same when the device is connected again, unlike the `id`.
    public let uid, name: String
    /// In samples a second.
    public var rate = 48_000.0
    public var isBuiltIn = false, isBluetooth = false
    /// The phone, which would light up for it, or a program that passes for a microphone. Only for somebody who chooses it.
    public var isLent = false
    /// Whether macOS uses it unless an app says otherwise.
    public var isStandard = false

    /// Under this name the app's settings keep the `uid` of the one that the person has chosen.
    public static let setting = "microphone"

    public static var all: [InputDevice] {
        let system = AudioHardwareSystem.shared, standard = (try? system.defaultInputDevice)?.id
        return ((try? system.devices) ?? []).compactMap { device in
            guard (try? device.canBeDefaultInputDevice) == true, let uid = try? device.uid, let name = try? device.name else { return nil }
            let way = try? device.transportType
            guard let rate = try? device.nominalSampleRate, rate > 0 else { return nil }
            return InputDevice(id: device.id, uid: uid, name: name, rate: rate, isBuiltIn: way == kAudioDeviceTransportTypeBuiltIn,
                               isBluetooth: way == kAudioDeviceTransportTypeBluetooth || way == kAudioDeviceTransportTypeBluetoothLE,
                               isLent: way.map(lent.contains) ?? false,
                               isStandard: device.id == standard)
        }
    }

    private static let lent = [kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate,
                               kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless]

    /// With the lid closed macOS cuts it off, and it still looks like one that works.
    public var isDeaf: Bool { isBuiltIn && Self.isLidClosed }

    /// The one to listen with now.
    public static var current: InputDevice? { pick(from: all, chosen: UserDefaults.standard.string(forKey: setting)) }

    /// A Bluetooth headset needs a second or two to switch its microphone on, and from then on all
    /// that plays in it sounds like a phone call. So the Mac listens with its own, unless its lid is closed.
    static func pick(from all: [InputDevice], chosen: String?, isLidClosed: Bool = isLidClosed) -> InputDevice? {
        let all = isLidClosed && all.contains { !$0.isBuiltIn && (!$0.isLent || $0.uid == chosen) } ? all.filter { !$0.isBuiltIn } : all
        let standard = all.first(where: \.isStandard) ?? all.first { isLidClosed && !$0.isLent }
        return all.first { $0.uid == chosen }
            ?? (standard?.isBluetooth == true && !isLidClosed ? all.first(where: \.isBuiltIn) : nil) ?? standard
    }

    private static var isLidClosed: Bool {
        let power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(power) }
        return IORegistryEntryCreateCFProperty(power, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool == true
    }
}
