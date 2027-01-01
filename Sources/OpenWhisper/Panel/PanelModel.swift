import Accessibility
import AppKit
import DictationKit
import Observation

/// What the panel under the sign in the menu bar shows, and what its keys do.
@MainActor @Observable
final class PanelModel {
    enum Key { case up, down, pageUp, pageDown, take, leave }

    /// What is looked for. Without it, all of them are there.
    var words = "" {
        didSet {
            guard words != oldValue else { return }
            (chosen, most) = (nil, Self.page)
            look()
        }
    }
    /// The newest first. Nil until they have been read.
    private(set) var rows: [Dictation]?
    /// The row that Return copies.
    private(set) var chosen: UUID?
    /// Another number whenever the chosen row has to come into view.
    private(set) var steps = 0

    /// What the key for talking is called right now. While Willow Voice runs, Fn belongs to it.
    @ObservationIgnored var talkKey = { NSRunningApplication.runningApplications(withBundleIdentifier: "com.seewillow.WillowMac").isEmpty ? "fn" : "right ⌥" }
    /// Where the rows are, from the upper left corner of the panel.
    @ObservationIgnored var places: [UUID: CGRect] = [:]

    /// The text is on the clipboard, and the panel has done what it is for.
    @ObservationIgnored var onCopy: (Dictation) -> Void = { _ in }
    @ObservationIgnored var onLeave = {}
    /// For somebody who cannot see which row is chosen.
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    private static let page = 100
    private let archive: Archive
    private let pasteboard: NSPasteboard
    private var most = PanelModel.page
    private var pointer = NSPoint.zero
    @ObservationIgnored private var looking: Task<Void, Never>?

    init(archive: Archive, pasteboard: NSPasteboard = .general) { (self.archive, self.pasteboard) = (archive, pasteboard) }

    /// It opens, and nothing of the last time is left.
    func begin() {
        (rows, chosen, places, pointer) = (nil, nil, [:], NSEvent.mouseLocation)
        words = ""
        look()
    }

    /// Reads the rows again, as when something was dictated while the panel is open.
    func look() {
        looking?.cancel()
        looking = Task {
            let found = words.isEmpty ? await archive.recent(most) : await archive.search(words, limit: most)
            guard !Task.isCancelled else { return }
            (rows, looking) = (found, nil)
            if row(chosen) == nil { choose(found.first) }
        }
    }

    /// Waits until the rows are there.
    func settle() async { await looking?.value }

    /// The last row has come into view.
    func more() {
        guard rows?.count == most else { return }
        most += Self.page
        look()
    }

    private func row(_ id: UUID?) -> Dictation? { rows?.first { $0.id == id } }

    private func choose(_ row: Dictation?) {
        (chosen, steps) = (row?.id, steps + 1)
        row.map { announce(String($0.text.prefix(200))) }
    }

    private func move(_ step: Int) {
        guard let rows, !rows.isEmpty else { return }
        let now = rows.firstIndex { $0.id == chosen } ?? 0
        choose(rows[min(max(now + step, 0), rows.count - 1)])
    }

    /// Only a pointer that moves chooses. Rows also run through under one that rests.
    func point(at row: Dictation, from place: NSPoint = NSEvent.mouseLocation) {
        if place != pointer { chosen = row.id }
        pointer = place
    }

    func press(_ key: Key) {
        guard let looking else { return act(key) }
        // Whoever is quick presses it before the search is through.
        Task {
            await looking.value
            act(key)
        }
    }

    private func act(_ key: Key) {
        switch key {
        case .up: move(-1)
        case .down: move(1)
        case .pageUp: move(-8)
        case .pageDown: move(8)
        case .take: row(chosen).map(copy)
        case .leave: onLeave()
        }
    }

    func copy(_ row: Dictation) {
        pasteboard.clearContents()
        pasteboard.setString(row.text, forType: .string)
        announce("Copied")
        onCopy(row)
    }
}
