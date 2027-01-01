import DictationKit
import Foundation
import Observation
import ServiceManagement

/// The settings as the lines of a page. What stands there and how it looks are apart.
@MainActor @Observable
final class Settings {
    enum Page { case all, microphones }

    struct Line {
        enum End: Equatable { case none, page, isOn(Bool) }
        let icon: String, name: String
        var value = "", end = End.none
        let act: @MainActor () -> Void

        /// What it is set to, for somebody who cannot see it.
        var spoken: String { if case .isOn(let isOn) = end { isOn ? "on" : "off" } else { value } }
    }

    /// What lies outside of the app. Tests bring their own.
    struct Mac {
        var microphones = { InputDevice.all }
        var opensAtLogin = { SMAppService.mainApp.status == .enabled }
        var openAtLogin: (Bool) throws -> Void = { try $0 ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
    }

    /// Whether other sound is muted while somebody talks. It is, as long as nobody has chosen.
    static let mutes = "mutesOtherSound"

    /// Nil while the panel shows the texts.
    private(set) var page: Page?
    /// The line that Return presses.
    var chosen = 0
    /// Another number whenever a key has chosen, because then the line has to come into view.
    private(set) var steps = 0
    /// What the lines say. It is looked up when a page opens and when something has changed.
    private var isMuting = true
    private var isOpening = false
    private var microphone: String?
    private var microphones: [InputDevice] = []

    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    private let defaults: UserDefaults
    private let mac: Mac

    init(defaults: UserDefaults = .standard, mac: Mac = Mac()) { (self.defaults, self.mac) = (defaults, mac) }

    // MARK: - Pages

    var title: String { page == .microphones ? "Microphone" : "Settings" }

    func go(to page: Page?) {
        let last = self.page
        (self.page, chosen) = (page, 0)
        guard page != nil else { return }
        look()
        // On the line that one comes from, or on what counts now.
        chosen = lines.firstIndex { last == .microphones ? $0.end == .page : $0.icon == "checkmark" } ?? 0
    }

    func back() { go(to: page == .microphones ? .all : nil) }

    func press(_ key: PanelModel.Key) {
        switch key {
        case .up, .pageUp: chosen = max(chosen - 1, 0)
        case .down, .pageDown: chosen = min(chosen + 1, lines.count - 1)
        case .take, .open: lines[chosen].act()
        case .leave: back()
        default: return
        }
        steps += 1
        if page != nil { announce("\(lines[chosen].name), \(lines[chosen].spoken)") }
    }

    private func look() {
        (isMuting, isOpening) = (defaults.object(forKey: Self.mutes) as? Bool ?? true, mac.opensAtLogin())
        (microphone, microphones) = (defaults.string(forKey: InputDevice.setting), mac.microphones())
    }

    // MARK: - What stands there

    var lines: [Line] {
        guard page != .microphones else {
            return [line("Automatic", nil)] + microphones.map { line($0.name, $0.uid, value: $0.isDeaf ? "the lid is closed" : "") }
        }
        return [
            Line(icon: "speaker.slash", name: "Mute other sound while you talk", end: .isOn(isMuting)) { self.set(!self.isMuting, Self.mutes) },
            Line(icon: "sunrise", name: "Open at login", end: .isOn(isOpening), act: openAtLogin),
            Line(icon: "mic", name: "Microphone", value: microphones.first { $0.uid == microphone }?.name ?? "Automatic", end: .page) { self.go(to: .microphones) },
        ]
    }

    /// One of the microphones. Nil stands for the one that fits best.
    private func line(_ name: String, _ uid: String?, value: String = "") -> Line {
        Line(icon: uid == microphone ? "checkmark" : "", name: name, value: value) { self.set(uid, InputDevice.setting) }
    }

    // MARK: - What the lines do

    private func set(_ value: Any?, _ setting: String) {
        defaults.set(value, forKey: setting)
        look()
    }

    private func openAtLogin() {
        let isWanted = !isOpening
        do { try mac.openAtLogin(isWanted) } catch { return onTrouble("macOS did not change it: \(error.reason)") }
        look()
        // Whoever has switched it off there has to switch it on there.
        if isWanted, !isOpening { onTrouble("Switch it on in System Settings under Login Items") }
    }
}

extension Error {
    /// Why, without the sentence around it.
    var reason: String { (self as NSError).localizedFailureReason ?? localizedDescription }
}
