import DictationKit
import Foundation
import Observation

/// The page with the names that are put right in what somebody dictates. They find one there, add one, or take one away.
@MainActor @Observable
final class Names {
    struct Name: Identifiable, Equatable {
        let name: String
        /// The spellings it was mistaken for, and those that were heard only once and do not count yet.
        var misheard = "", once = ""
        /// Whether it is only what was typed, and could be added.
        var isNew = false
        var id: String { isNew ? "+\(name)" : name }
    }

    /// What is looked for, or a new name.
    var typed = "" {
        didSet {
            guard typed != oldValue else { return }
            choice.search(typed)
            find()
        }
    }
    /// The newest first, and last of all what was typed, if it is no name yet.
    private(set) var rows: [Name] = []
    private(set) var choice = Choice<String>()
    /// The row that shows all of its spellings.
    private(set) var opened: String?
    let bin = Bin<String>()

    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    private let words: Words
    private var all: [Name] = []
    var count: Int { all.count }
    var file: URL { words.file }

    init(words: Words) {
        self.words = words
        bin.onEmpty = { [weak self] in
            words.forget($0)
            self?.read()
        }
    }

    func begin() {
        (typed, opened) = ("", nil)
        read()
    }

    private func read() {
        var seen: Set<String> = []
        all = words.spellings.reversed().filter { seen.insert($0.name).inserted }.map { Name(name: $0.name, misheard: $0.misheard.joined(separator: ", "), once: $0.once.joined(separator: ", ")) }
        find()
    }

    private func find() {
        let wanted = Archive.words(in: typed), new = typed.trimmingCharacters(in: .whitespaces)
        rows = all.filter { row in wanted.allSatisfy { "\(row.name) \(row.misheard) \(row.once)".localizedStandardContains($0) } }
        let isThere = all.contains { $0.id != bin.id && $0.name.caseInsensitiveCompare(new) == .orderedSame }
        if !new.isEmpty, !isThere, Words.isFit(new) { rows.append(Name(name: new, isNew: true)) }
        if !rows.contains(where: { $0.id == choice.id }) { choice.take(rows.first { $0.id != bin.id }?.id) }
    }

    // MARK: - Keys

    /// False for a key that belongs to the name that is being typed.
    func press(_ key: PanelModel.Key, isHeld: Bool) -> Bool {
        switch key {
        case .open where !choice.isAmongRows, .delete where !choice.isAmongRows, .undo where bin.id == nil: return false
        case _ where isHeld && !key.moves: return true
        case .up: move(-1)
        case .down: move(1)
        case .pageUp: move(-8)
        case .pageDown: move(8)
        case .take, .open: rows.first { $0.id == choice.id }.map(press)
        case .delete: rows.first { $0.id == choice.id }.map(delete)
        case .undo: undo()
        default: return false
        }
        return true
    }

    private func move(_ step: Int) {
        choice.move(step, through: rows.map(\.id).filter { $0 != bin.id })
        rows.first { $0.id == choice.id }.map { announce($0.spoken) }
    }

    func point(at row: Name) { choice.point(at: row.id) }

    /// A new name is added. One that is there shows all of its spellings, or the first ones again.
    func press(_ row: Name) {
        guard row.isNew else {
            choice.take(row.id)
            return opened = opened == row.id ? nil : row.id
        }
        // The same name can have been taken away a moment ago, to be written in another way.
        bin.empty()
        words.learn(row.name)
        guard words.all.contains(row.name) else { return onTrouble("The list of names cannot be changed") }
        typed = ""
        read()
        choice.take(row.name)
        announce("\(row.name) added")
    }

    func delete(_ row: Name) {
        guard !row.isNew else { return }
        bin.empty()
        announce("Deleted")
        choice.leave(row.id, of: rows.map(\.id))
        bin.take(row.id)
    }

    func undo() {
        guard let name = bin.giveBack() else { return }
        choice.take(name)
        announce(name)
    }
}

extension Names.Name {
    /// For somebody who cannot see it.
    var spoken: String { isNew ? "Add \(name)" : "\(name)\(misheard.isEmpty ? "" : ", misheard as \(misheard)")\(once.isEmpty ? "" : ", once as \(once)")" }
}
