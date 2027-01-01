import Accessibility
import AppKit
import DictationKit
import Observation

/// What the panel under the sign in the menu bar shows, and what its keys do.
@MainActor @Observable
final class PanelModel {
    enum Key { case up, down, pageUp, pageDown, take, open, leave, play, correct, delete, undo, settings }

    /// What is looked for. Without it, all of them are there.
    var words = "" {
        didSet {
            guard words != oldValue else { return }
            close()
            (isAmongRows, chosen, most) = (words.isEmpty, nil, Self.page)
            look()
        }
    }
    /// The newest first. Nil until they have been read.
    private(set) var rows: [Dictation]?
    /// The row that Return copies.
    private(set) var chosen: UUID?
    /// The row that shows all of its text.
    private(set) var opened: UUID?
    /// What was said, when it is opened and its sound is there.
    private(set) var sound: Sound?
    /// The opened text while it is being corrected.
    var correction: String?
    /// The row that can still come back.
    private(set) var deleted: UUID?
    /// What went wrong, in one line.
    private(set) var trouble: String?
    /// Another number whenever the chosen row has to come into view.
    private(set) var steps = 0
    /// How many pages further the opened text has to go.
    private(set) var pages = 0

    /// Where the rows are, from the upper left corner of the panel.
    @ObservationIgnored var places: [UUID: CGRect] = [:]

    /// The text is on the clipboard, and the panel has done what it is for.
    @ObservationIgnored var onCopy: (Dictation) -> Void = { _ in }
    /// The person has corrected a text, from this to that.
    @ObservationIgnored var onCorrection: (String, String) -> Void = { _, _ in }
    @ObservationIgnored var onLeave = {}
    /// For somebody who cannot see which row is chosen.
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    private static let page = 100
    private let archive: Archive
    private let pasteboard: NSPasteboard
    private var most = PanelModel.page
    private var pointer = NSPoint.zero
    /// Whether the person goes through the rows. While they type words, Space is a space.
    private var isAmongRows = true
    @ObservationIgnored private var looking: Task<Void, Never>?
    /// Until the sound of the opened one is there.
    @ObservationIgnored private(set) var opening: Task<Void, Never>?
    /// Until a deleted row is gone for good.
    @ObservationIgnored private var waiting: Task<Void, Error>?
    /// What is on its way to the disk.
    @ObservationIgnored private(set) var writing: Task<Void, Never>?

    /// The page that can stand in the place of the texts.
    let settings: Settings

    init(archive: Archive, settings: Settings, pasteboard: NSPasteboard = .general) {
        (self.archive, self.settings, self.pasteboard) = (archive, settings, pasteboard)
        settings.onChange = { [weak self] in self?.look() }
        settings.onTrouble = { [weak self] in self?.complain($0) }
        settings.onLeave = { [weak self] in self?.onLeave() }
        settings.announce = { [weak self] in self?.announce($0) }
    }

    /// It opens, and nothing of the last time is left.
    func begin() {
        (rows, chosen, places, pointer, isAmongRows) = (nil, nil, [:], NSEvent.mouseLocation, true)
        words = ""
        look()
    }

    /// It closes. What was corrected or deleted last counts from now on, and trouble has been seen.
    func end() {
        trouble = nil
        settings.end()
        close()
        remove()
    }

    /// The app quits. The main thread waits here until everything is on the disk, because nothing goes on after it.
    func finish() {
        end()
        let done = DispatchSemaphore(value: 0)
        Task.detached { [writing, archive] in
            await writing?.value
            await archive.finish()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
    }

    /// Reads the rows again, as when something was dictated while the panel is open.
    func look() {
        looking?.cancel()
        looking = Task {
            await writing?.value
            let all = words.isEmpty ? await archive.recent(most) : await archive.search(words, limit: most + 1)
            guard !Task.isCancelled else { return }
            // Whoever says what they look for has just dictated it, and does not look for that.
            let others = all.filter { $0.text != words }, found = Array((others.isEmpty ? all : others).prefix(most))
            (rows, looking) = (found, nil)
            if row(chosen) == nil { choose(found.first { $0.id != deleted }) }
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
        isAmongRows = true
        guard let rows = rows?.filter({ $0.id != deleted }), !rows.isEmpty else { return }
        let now = rows.firstIndex { $0.id == chosen } ?? 0
        choose(rows[min(max(now + step, 0), rows.count - 1)])
    }

    /// Only a pointer that moves chooses. Rows also run through under one that rests.
    func point(at row: Dictation, from place: NSPoint = NSEvent.mouseLocation) {
        if place != pointer { chosen = row.id }
        pointer = place
    }

    /// False for a key that belongs to the text that is being written. `isHeld` when it comes again because nobody has let go of it:
    /// then it may go on through the rows, but not delete one after the other.
    func press(_ key: Key, isHeld: Bool = false) -> Bool {
        if correction != nil {
            if key == .take { save() } else if key == .leave { correction = nil } else { return false }
            return true
        }
        switch key {
        case _ where settings.page != nil: break
        case .open where !isAmongRows, .delete where !isAmongRows, .undo where deleted == nil: return false
        default: break
        }
        if isHeld, ![.up, .down, .pageUp, .pageDown].contains(key) { return true }
        if key == .settings || settings.page != nil {
            key == .settings ? toggleSettings() : settings.press(key)
            return true
        }
        guard let looking else { act(key); return true }
        // Whoever is quick presses it before the search is through.
        Task {
            await looking.value
            act(key)
        }
        return true
    }

    private func act(_ key: Key) {
        let row = row(chosen)
        switch key {
        case .up: move(-1)
        case .down: move(1)
        case .pageUp: turn(-1)
        case .pageDown: turn(1)
        case .take: if let row { copy(row) } else if hasNothing { settings.willow?.act() }
        case .open: row.map(open)
        case .leave: onLeave()
        case .play: row.map(play)
        case .correct: row.map(correct)
        case .delete: row.map(delete)
        case .undo: undo()
        case .settings: break
        }
    }

    /// Nobody has dictated anything yet.
    var hasNothing: Bool { rows?.isEmpty == true && words.isEmpty }

    func toggleSettings() {
        close()
        settings.go(to: settings.page == nil ? .all : nil)
    }

    /// In an opened text, or in the list.
    private func turn(_ way: Int) { if opened != nil, opened == chosen { pages += way } else { move(8 * way) } }

    // MARK: - What can be done with a row

    func copy(_ row: Dictation) {
        close()
        // It may have been corrected just now.
        let row = self.row(row.id) ?? row
        pasteboard.clearContents()
        pasteboard.setString(row.text, forType: .string)
        announce("Copied")
        onCopy(row)
    }

    /// Opens it, or closes it again.
    func open(_ row: Dictation) { open(row, plays: false) }

    private func open(_ row: Dictation, plays: Bool) {
        let wasOpen = opened == row.id
        close()
        (chosen, opened, steps) = (row.id, wasOpen ? nil : row.id, steps + 1)
        guard !wasOpen else { return }
        opening = Task {
            let url = await archive.sound(of: row.id)
            guard opened == row.id else { return }
            sound = url.flatMap(Sound.init)
            if plays { play(row) }
        }
    }

    private func close() {
        save()
        sound?.stop()
        (opened, sound) = (nil, nil)
    }

    /// Or pauses it.
    func play(_ row: Dictation) {
        guard opened == row.id else { return open(row, plays: true) }
        if let sound { sound.toggle() } else { complain("There is no sound of this one") }
    }

    func correct(_ row: Dictation) {
        if opened != row.id { open(row) }
        correction = row.text
    }

    func save() {
        guard let text = correction, let i = rows?.firstIndex(where: { $0.id == opened }) else { return }
        correction = nil
        // With nothing in it, it would be deleted without a way back.
        guard text != rows![i].text, text.contains(where: { !$0.isWhitespace }) else { return }
        onCorrection(rows![i].text, text)
        rows![i].text = text
        let id = rows![i].id
        write("The correction was not saved") { try await $0.change(id, text: text) }
    }

    /// For some seconds its row only says that it is deleted, and it can come back.
    func delete(_ row: Dictation) {
        remove()
        if opened == row.id {
            correction = nil
            close()
        }
        announce("Deleted")
        // On to its neighbour, so that the same key deletes the next one.
        chosen = row.id
        move(row.id == rows?.last?.id ? -1 : 1)
        if chosen == row.id { chosen = nil }
        deleted = row.id
        waiting = Task {
            try await Task.sleep(for: .seconds(6))
            remove()
        }
    }

    func undo() {
        waiting?.cancel()
        let row = row(deleted)
        deleted = nil
        row.map(choose)
    }

    private func remove() {
        waiting?.cancel()
        guard let id = deleted else { return }
        deleted = nil
        rows?.removeAll { $0.id == id }
        write("It was not deleted") { try await $0.delete(id) }
    }

    /// One after the other, and away from the main thread.
    private func write(_ trouble: String, _ act: @escaping @Sendable (Archive) async throws -> Void) {
        writing = Task.detached { [writing, archive] in
            await writing?.value
            do { try await act(archive) } catch {
                await self.complain("\(trouble): \(error.reason)")
                await self.look()
            }
        }
    }

    private func complain(_ trouble: String) {
        self.trouble = trouble
        announce(trouble)
    }
}
