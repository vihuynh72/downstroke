import Foundation
import Testing
@testable import DictationKit
@testable import OpenWhisper

/// Keeps what is set in memory, so that no test leaves a file in the person's preferences.
final class Memory: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

extension Settings.Mac {
    /// A Mac on which nothing is and nothing happens. The real one would change the login items.
    static let empty = Settings.Mac(microphones: { [] }, opensAtLogin: { false }, openAtLogin: { _ in })
}

@MainActor @Suite final class SettingsTests {
    private let defaults = Memory()
    private var mac = Settings.Mac.empty
    private var trouble: [String] = []
    /// Made when it is first asked for, so that a test can change the Mac before.
    private lazy var settings = {
        let settings = Settings(defaults: defaults, mac: mac)
        settings.onTrouble = { [unowned self] in trouble.append($0) }
        return settings
    }()

    private func line(_ name: String) throws -> Settings.Line { try #require(settings.lines.first { $0.name.hasPrefix(name) }) }

    @Test func otherSoundIsMutedUntilSomebodySwitchesItOff() throws {
        settings.go(to: .all)
        #expect(try line("Mute").end == .isOn(true) && defaults.object(forKey: "mutesOtherSound") == nil)
        try line("Mute").act()
        settings.go(to: .all)
        #expect(try line("Mute").end == .isOn(false) && defaults.object(forKey: "mutesOtherSound") as? Bool == false)
        try line("Mute").act()
        #expect(try line("Mute").end == .isOn(true))
    }

    @Test func itOpensAtLoginOnlyWhenMacOSSaysSo() throws {
        var isOn = false, isAllowed = true, fault: POSIXError?
        mac.opensAtLogin = { isOn }
        mac.openAtLogin = { wanted in
            if let fault { throw fault }
            isOn = wanted && isAllowed
        }
        settings.go(to: .all)
        try line("Open at login").act()
        #expect(try line("Open at login").end == .isOn(true) && isOn)
        try line("Open at login").act()
        #expect(try line("Open at login").end == .isOn(false) && trouble.isEmpty)
        isAllowed = false
        try line("Open at login").act()
        #expect(try line("Open at login").end == .isOn(false) && trouble == ["Switch it on in System Settings under Login Items"])
        fault = POSIXError(.EPERM)
        try line("Open at login").act()
        #expect(trouble.last == "macOS did not change it: Operation not permitted")
    }

    @Test func aMicrophoneIsChosenOnAPageOfItsOwn() throws {
        mac.microphones = { [InputDevice(id: 1, uid: "air", name: "MacBook Air Microphone"), InputDevice(id: 2, uid: "desk", name: "Studio Display Microphone")] }
        func press(_ keys: PanelModel.Key...) { keys.forEach(settings.press) }
        settings.go(to: .all)
        #expect(try line("Microphone").value == "Automatic")
        press(.down, .down, .take)
        #expect(settings.title == "Microphone" && settings.lines.map(\.name) == ["Automatic", "MacBook Air Microphone", "Studio Display Microphone"])
        press(.down, .down, .down, .take)
        #expect(defaults.string(forKey: InputDevice.setting) == "desk" && settings.lines.map(\.icon) == ["", "", "checkmark"])
        // Back on the line that led there, and in again on what counts.
        press(.leave)
        #expect(settings.page == .all && settings.lines[settings.chosen].value == "Studio Display Microphone")
        press(.take)
        #expect(settings.chosen == 2)
        press(.up, .up, .up, .take, .leave, .leave)
        #expect(defaults.string(forKey: InputDevice.setting) == nil && settings.page == nil)
    }
}
