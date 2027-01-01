import AppKit
import DictationKit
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
        /// From 0 to 1, while it is at work.
        var way: Double?
        /// Whether another group begins with it.
        var isApart = false
        let act: @MainActor () -> Void

        /// What it is set to, for somebody who cannot see it.
        var spoken: String { if case .isOn(let isOn) = end { isOn ? "on" : "off" } else { value } }
    }

    /// What lies outside of the app. Tests bring their own.
    struct Mac {
        var willow = URL.applicationSupportDirectory.appending(path: "com.seewillow.WillowMac")
        var microphones = { InputDevice.all }
        var opensAtLogin = { SMAppService.mainApp.status == .enabled }
        var openAtLogin: (Bool) throws -> Void = { try $0 ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        var show: (URL) -> Void = { NSWorkspace.shared.open($0) }
        var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    }

    /// Nil while the panel shows the texts.
    private(set) var page: Page?
    /// The line that Return presses, by its number.
    private(set) var choice = Choice<Int>()
    /// How many files of Willow Voice have been looked at, while its history is brought along.
    private var brought: (done: Int, total: Int)?
    /// What has become of it.
    private var news = ""
    /// What the lines say. It is looked up when a page opens and when something has changed.
    private var isMuting = true
    private var isOpening = false
    private var microphone: String?
    private var microphones: [InputDevice] = []
    private var count = 0

    /// There are other texts now.
    @ObservationIgnored var onChange = {}
    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }
    /// The person goes on in another app.
    @ObservationIgnored var onLeave = {}
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    private let archive: Archive
    private let folder: URL
    private let defaults: UserDefaults
    private let mac: Mac
    /// What takes longer, one after the other.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(archive: Archive, folder: URL = Archive.standardFolder, defaults: UserDefaults = .standard, mac: Mac = Mac()) {
        (self.archive, self.folder, self.defaults, self.mac) = (archive, folder, defaults, mac)
    }

    // MARK: - Pages

    var title: String { page == .microphones ? "Microphone" : "Settings" }

    func go(to page: Page?) {
        let last = self.page
        self.page = page
        guard page != nil else { return }
        look()
        // On the line that one comes from, or on what counts now.
        choice.take(lines.firstIndex { last == .microphones ? $0.end == .page : $0.icon == "checkmark" } ?? 0)
        Task { count = await archive.recent(.max).count }
    }

    func back() { go(to: page == .microphones ? .all : nil) }

    /// The panel closes. What goes on here goes on.
    func end() {
        go(to: nil)
        news = ""
    }

    private var line: Line? { choice.id.flatMap { lines.indices.contains($0) ? lines[$0] : nil } }

    func point(at line: Int) { choice.point(at: line) }

    func press(_ key: PanelModel.Key) {
        switch key {
        case .up, .pageUp: choice.move(-1, through: Array(lines.indices))
        case .down, .pageDown: choice.move(1, through: Array(lines.indices))
        case .take, .open: line?.act()
        case .leave: back()
        default: return
        }
        if page != nil { line.map { announce("\($0.name), \($0.spoken)") } }
    }

    private func look() {
        (isMuting, isOpening) = (defaults.object(forKey: Hush.setting) as? Bool ?? true, mac.opensAtLogin())
        (microphone, microphones) = (defaults.string(forKey: InputDevice.setting), mac.microphones())
    }

    // MARK: - What stands there

    var lines: [Line] {
        guard page != .microphones else {
            return [line("Automatic", nil)] + microphones.map { line($0.name, $0.uid, value: $0.isDeaf ? "the lid is closed" : "") }
        }
        var lines = [
            Line(icon: "speaker.slash", name: "Mute other sound while you talk", end: .isOn(isMuting)) { self.set(!self.isMuting, Hush.setting) },
            Line(icon: "sunrise", name: "Open at login", end: .isOn(isOpening), act: openAtLogin),
            Line(icon: "mic", name: "Microphone", value: microphones.first { $0.uid == microphone }?.name ?? "Automatic", end: .page) { self.go(to: .microphones) },
        ]
        if let willow { lines.append(willow) }
        lines += [
            Line(icon: "folder", name: "Show the files in the Finder", isApart: willow == nil, act: show),
            Line(icon: "trash", name: "Move everything to the Trash", value: "\(count.formatted()) text\(count == 1 ? "" : "s")", act: throwAway),
        ]
        return lines
    }

    /// The history of Willow Voice, when there is one on this Mac.
    var willow: Line? {
        guard FileManager.default.fileExists(atPath: mac.willow.path) else { return nil }
        return Line(icon: "square.and.arrow.down", name: "Bring along your Willow Voice history",
                    value: brought.map { "\($0.done.formatted()) of \($0.total.formatted())" } ?? news,
                    way: brought.map { Double($0.done) / Double(max($0.total, 1)) }, isApart: true, act: bringAlong)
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

    private func show() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        mac.show(folder)
        onLeave()
    }

    private func bringAlong() {
        guard brought == nil else { return }
        brought = (0, 0)
        take("Your history did not come along") { [self] in
            defer { brought = nil }
            let added = try await archive.bringAlong(from: mac.willow) { done, total in
                // There can be thousands.
                if done % 25 == 0 { Task { @MainActor in if self.brought != nil { self.brought = (done, total) } } }
            }
            news = added == 0 ? "nothing new" : "\(added.formatted()) added"
        }
    }

    private func throwAway() {
        guard count > 0 else { return }
        take("The Trash did not take it") { [self] in try await archive.throwAway(mac.trash) }
    }

    private func take(_ trouble: String, _ act: @escaping @MainActor () async throws -> Void) {
        work = Task { [work] in
            await work?.value
            do { try await act() } catch { onTrouble("\(trouble): \(error.reason)") }
            count = await archive.recent(.max).count
            onChange()
        }
    }
}

extension Error {
    /// Why, without the sentence around it.
    var reason: String { (self as NSError).localizedFailureReason ?? localizedDescription }
}
