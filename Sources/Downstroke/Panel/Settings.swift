import AppKit
import DictationKit
import Observation
import ServiceManagement

/// The settings as the lines of a page. What stands there and how it looks are apart.
@MainActor @Observable
final class Settings {
    enum Page: Equatable {
        case all, microphones, names, pages, page(Int), history

        /// The one that leads to it.
        var parent: Page? {
            switch self {
            case .all: nil
            case .page: .pages
            default: .all
            }
        }
    }

    struct Line {
        enum End: Equatable { case none, page(Page), isOn(Bool) }
        let icon: String, name: String
        var value = "", end = End.none
        /// Whether another group begins with it.
        var isApart = false
        /// From 0 to 1, while it is at work.
        var way: Double?
        let act: @MainActor () -> Void

        /// What it is set to, for somebody who cannot see it.
        var spoken: String { if case .isOn(let isOn) = end { isOn ? "on" : "off" } else { value } }
    }

    /// What lies outside of the app. Tests bring their own.
    struct Mac {
        private static let willowVoice = "com.seewillow.WillowMac"
        var willow = URL.applicationSupportDirectory.appending(path: willowVoice)
        var hasWillow = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: willowVoice) != nil }
        var closeWillow = { NSRunningApplication.runningApplications(withBundleIdentifier: willowVoice).forEach { $0.terminate() } }
        var clearDive = URL.applicationSupportDirectory.appending(path: "Clear Dive")
        var microphones = { InputDevice.all }
        var opensAtLogin = { SMAppService.mainApp.status == .enabled }
        var openAtLogin: (Bool) throws -> Void = { try $0 ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        var show: (URL) -> Void = { NSWorkspace.shared.open($0) }
        var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    }

    /// Whether Willow Voice is closed whenever it opens. The bar sets it too, for somebody who takes this app instead.
    static let closesWillow = "closesWillow"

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
    private var isChiming = true
    private var isOpening = false
    /// Nil for somebody who does not have it.
    private var isClosingWillow: Bool?
    private var microphone: String?
    private var microphones: [InputDevice] = []
    private var count = 0

    /// There are other texts now.
    @ObservationIgnored var onChange = {}
    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }
    /// The person goes on in another app.
    @ObservationIgnored var onLeave = {}
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    /// What stands on the page with the names, and on those for Scribe.
    let names: Names, pages: Pages
    private let archive: Archive
    private let folder: URL
    private let defaults: UserDefaults
    private let mac: Mac
    /// What takes longer, one after the other.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(archive: Archive, folder: URL = Archive.standardFolder, defaults: UserDefaults = .standard, mac: Mac = Mac()) {
        (self.archive, self.folder, self.defaults, self.mac) = (archive, folder, defaults, mac)
        names = Names(words: Words(file: folder.appending(path: "words.txt")))
        pages = Pages(folder: folder, clearDive: mac.clearDive)
        names.onTrouble = { [weak self] in self?.onTrouble($0) }
        pages.onTrouble = { [weak self] in self?.onTrouble($0) }
        names.announce = { [weak self] in self?.announce($0) }
    }

    // MARK: - Pages

    var title: String {
        switch page {
        case .microphones: "Microphone"
        case .names: "Names"
        case .pages: "How you write"
        case .page(let number): Pages.all[number].title
        case .history: "History"
        case .all, nil: "Settings"
        }
    }

    /// The file that the page shows, for somebody who would rather change it in an editor.
    var file: URL? { page == .names ? names.file : pages.file }

    func go(to page: Page?) {
        // What was taken away there is gone for good now.
        names.bin.empty()
        guard pages.close() else { return }
        let last = self.page
        self.page = page
        if case .page(let number) = page { return pages.open(number) }
        guard page != nil else { return }
        look()
        // On the line that one comes from, or on what counts now.
        choice.take(lines.firstIndex { $0.icon == "checkmark" || last.map { .page($0) } == $0.end } ?? 0)
        Task { count = await archive.recent(.max).count }
    }

    func back() { go(to: page?.parent) }

    /// The panel closes. What goes on here goes on.
    func end() {
        go(to: nil)
        news = ""
    }

    private var line: Line? { choice.id.flatMap { lines.indices.contains($0) ? lines[$0] : nil } }

    func point(at line: Int) { choice.point(at: line) }

    /// False for a key that belongs to what is being typed.
    func press(_ key: PanelModel.Key, isHeld: Bool = false) -> Bool {
        if page == .names, ![.leave, .file].contains(key) { return names.press(key, isHeld: isHeld) }
        if pages.number != nil, ![.leave, .file].contains(key) { return false }
        switch key {
        case _ where isHeld && !key.moves: return true
        case .up, .pageUp: choice.move(-1, through: Array(lines.indices))
        case .down, .pageDown: choice.move(1, through: Array(lines.indices))
        case .take, .open: line?.act()
        case .leave: back()
        case .file: openFile()
        default: return true
        }
        if page != nil, page != .names, pages.number == nil { line.map { announce("\($0.name), \($0.spoken)") } }
        return true
    }

    private func look() {
        (isMuting, isOpening) = (defaults.object(forKey: Hush.setting) as? Bool ?? true, mac.opensAtLogin())
        isChiming = Chime.isWanted(in: defaults)
        isClosingWillow = mac.hasWillow() ? defaults.bool(forKey: Self.closesWillow) : nil
        (microphone, microphones) = (defaults.string(forKey: InputDevice.setting), mac.microphones())
        names.begin()
    }

    // MARK: - What stands there

    var lines: [Line] {
        switch page {
        case .microphones: return [line("Automatic", nil)] + microphones.map { line($0.name, $0.uid, value: $0.isDeaf ? "the lid is closed" : "") }
        case .pages: return Pages.all.enumerated().map { i, page in Line(icon: page.icon, name: page.name, end: .page(.page(i))) { self.go(to: .page(i)) } }
        case .history: return [willow].compactMap { $0 } + [
            Line(icon: "folder", name: "Show the files in the Finder", act: show),
            Line(icon: "trash", name: "Move everything to the Trash", value: texts, act: throwAway),
        ]
        default: break
        }
        var lines = [
            Line(icon: "speaker.slash", name: "Mute other sound while you talk", end: .isOn(isMuting)) { self.set(!self.isMuting, Hush.setting) },
            Line(icon: "bell", name: "Chime when it starts and stops", end: .isOn(isChiming)) { self.set(!self.isChiming, Chime.setting) },
            Line(icon: "sunrise", name: "Open at login", end: .isOn(isOpening), act: openAtLogin),
        ]
        if let isClosingWillow {
            lines.append(Line(icon: "xmark.circle", name: "Close Willow Voice when it opens", end: .isOn(isClosingWillow)) {
                self.set(!isClosingWillow, Self.closesWillow)
                // It may be open right now, and then both would write the same text.
                if !isClosingWillow { self.mac.closeWillow() }
            })
        }
        return lines + [
            Line(icon: "mic", name: "Microphone", value: microphones.first { $0.uid == microphone }?.name ?? "Automatic", end: .page(.microphones)) { self.go(to: .microphones) },
            Line(icon: "character.book.closed", name: "Names", value: names.count.formatted(), end: .page(.names), isApart: true) { self.go(to: .names) },
            Line(icon: "signature", name: "How you write", end: .page(.pages)) { self.go(to: .pages) },
            Line(icon: "clock", name: "History", value: texts, end: .page(.history)) { self.go(to: .history) },
        ]
    }

    private var texts: String { "\(count.formatted()) text\(count == 1 ? "" : "s")" }

    /// The history of Willow Voice, when there is one on this Mac.
    var willow: Line? {
        guard FileManager.default.fileExists(atPath: mac.willow.path) else { return nil }
        return Line(icon: "square.and.arrow.down", name: "Bring along your Willow Voice history",
                    value: brought.map { "\($0.done.formatted()) of \($0.total.formatted())" } ?? news,
                    way: brought.map { Double($0.done) / Double(max($0.total, 1)) }, act: bringAlong)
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

    func openFile() {
        guard let file, pages.close() else { return }
        names.bin.empty()
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) { try? Data().write(to: file) }
        mac.show(file)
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
