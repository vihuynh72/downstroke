import Foundation
import Testing
@testable import DictationKit
@testable import Downstroke

/// Keeps what is set in memory, so that no test leaves a file in the person's preferences.
final class Memory: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

extension Settings.Mac {
    /// A Mac on which nothing is and nothing happens. The real one would change the login items and read the real history.
    static let empty = Settings.Mac(willow: URL(filePath: "/nowhere"), hasWillow: { false }, closeWillow: {}, clearDive: URL(filePath: "/nowhere"), microphones: { [] }, opensAtLogin: { false }, openAtLogin: { _ in }, show: { _ in },
                                    trash: { _ in throw CocoaError(.featureUnsupported) })
}

@MainActor @Suite final class SettingsTests {
    private let folder = URL.temporaryDirectory.appending(path: "settings-\(UUID().uuidString)"), defaults = Memory()
    private var ours: URL { folder.appending(path: "ours") }
    private lazy var archive = Archive(folder: ours)
    private var mac = Settings.Mac.empty
    private var trouble: [String] = [], changes = 0
    /// Made when it is first asked for, so that a test can change the Mac before.
    private lazy var settings = {
        let settings = Settings(archive: archive, folder: ours, defaults: defaults, mac: mac)
        settings.onTrouble = { [weak self] in self?.trouble.append($0) }
        settings.onChange = { [weak self] in self?.changes += 1 }
        return settings
    }()

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func line(_ name: String) throws -> Settings.Line { try #require(settings.lines.first { $0.name.hasPrefix(name) }) }
    private func names(in folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
    /// It is there a moment after the page has opened.
    private func count(is texts: String) async throws {
        for _ in 0..<1_000 where try line("Move everything").value != texts { await Task.yield() }
        #expect(try line("Move everything").value == texts)
    }
    private func said(_ text: String) -> Dictation { Dictation(seconds: 1, heard: text, text: text) }

    @Test func otherSoundIsMutedUntilSomebodySwitchesItOff() throws {
        settings.go(to: .all)
        #expect(try line("Mute").end == .isOn(true) && defaults.object(forKey: "mutesOtherSound") == nil)
        try line("Mute").act()
        settings.go(to: .all)
        #expect(try line("Mute").end == .isOn(false) && defaults.object(forKey: "mutesOtherSound") as? Bool == false)
        try line("Mute").act()
        #expect(try line("Mute").end == .isOn(true))
    }

    /// Whoever has chosen this app instead of Willow Voice in the bar can go back here.
    @Test func onlySomebodyWhoHasWillowVoiceIsAskedWhetherItCloses() throws {
        var closed = 0
        defaults.set(true, forKey: "closesWillow")
        mac.hasWillow = { true }
        mac.closeWillow = { closed += 1 }
        settings.go(to: .all)
        #expect(try line("Close Willow Voice").end == .isOn(true))
        try line("Close Willow Voice").act()
        #expect(try line("Close Willow Voice").end == .isOn(false) && !defaults.bool(forKey: "closesWillow") && closed == 0)
        // It may be open while somebody switches it on.
        try line("Close Willow Voice").act()
        #expect(try line("Close Willow Voice").end == .isOn(true) && defaults.bool(forKey: "closesWillow") && closed == 1)
        let other = Settings(archive: archive, folder: ours, defaults: defaults, mac: .empty)
        other.go(to: .all)
        #expect(!other.lines.contains { $0.name.contains("Willow") })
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
        try line("Chime when it starts and stops").act()
        #expect(try line("Chime when it starts and stops").end == .isOn(false))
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
        func press(_ keys: PanelModel.Key...) { keys.forEach { _ = settings.press($0) } }
        settings.go(to: .all)
        #expect(try line("Microphone").value == "Automatic")
        press(.down, .down, .down, .take)
        #expect(settings.title == "Microphone" && settings.lines.map(\.name) == ["Automatic", "MacBook Air Microphone", "Studio Display Microphone"])
        press(.down, .down, .down, .take)
        #expect(defaults.string(forKey: InputDevice.setting) == "desk" && settings.lines.map(\.icon) == ["", "", "checkmark"])
        // Back on the line that led there, and in again on what counts.
        press(.leave)
        #expect(settings.page == .all && settings.lines[settings.choice.id!].value == "Studio Display Microphone")
        press(.take)
        #expect(settings.choice.id == 2)
        press(.up, .up, .up, .take, .leave, .leave)
        #expect(defaults.string(forKey: InputDevice.setting) == nil && settings.page == nil)
    }

    @Test func theHistoryOfWillowVoiceComesAlong() async throws {
        #expect(settings.willow == nil)
        mac.willow = folder.appending(path: "willow")
        let other = Settings(archive: archive, folder: ours, defaults: defaults, mac: mac), transcripts = mac.willow.appending(path: "Transcripts")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        for i in 0..<60 { try Data(#"{"text":"text \#(i)","date":\#(800_000_000 + i)}"#.utf8).write(to: transcripts.appending(path: "\(UUID()).json")) }
        // Pressed twice, it still comes once.
        other.willow?.act()
        #expect(other.willow?.way == 0)
        other.willow?.act()
        await other.work?.value
        #expect(other.willow?.value == "60 added" && other.willow?.way == nil && other.lines.last?.value == "60 texts")
        other.willow?.act()
        await other.work?.value
        #expect(other.willow?.value == "nothing new")
        #expect(await archive.recent(99).count == 60)
    }

    @Test func everythingGoesIntoTheTrashInOneFolder() async throws {
        let bin = folder.appending(path: "bin")
        mac.trash = { try FileManager.default.moveItem(at: $0, to: bin) }
        try await archive.keep(said("one"), sound: [Float](repeating: 0.1, count: 16_000))
        try await archive.keep(said("two"), sound: [])
        try Data().write(to: ours.appending(path: "words.txt"))
        settings.go(to: .history)
        try await count(is: "2 texts")
        try line("Move everything").act()
        await settings.work?.value
        #expect(try line("Move everything").value == "0 texts" && changes == 1 && trouble.isEmpty)
        #expect(try names(in: ours) == ["words.txt"] && names(in: bin) == ["sounds", "texts"])
        #expect(await archive.recent(9).isEmpty)
        // What is dictated afterwards is kept as ever.
        try await archive.keep(said("three"), sound: [])
        #expect(await Archive(folder: ours).recent(9).map(\.text) == ["three"])
    }

    @Test func whatTheTrashDoesNotTakeIsStillThere() async throws {
        settings.go(to: .history)
        // With nothing there, nothing goes anywhere.
        try line("Move everything").act()
        #expect(settings.work == nil)
        try await archive.keep(said("one"), sound: [])
        settings.go(to: .history)
        try await count(is: "1 text")
        try line("Move everything").act()
        await settings.work?.value
        #expect(trouble.count == 1 && trouble[0].hasPrefix("The Trash did not take it: "))
        #expect(try line("Move everything").value == "1 text" && names(in: ours) == ["texts"])
        for archive in [archive, Archive(folder: ours)] { #expect(await archive.recent(9).map(\.text) == ["one"]) }
    }
}
