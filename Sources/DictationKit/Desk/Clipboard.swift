import AppKit

/// Lends the clipboard for a paste, and gives the person back what they had copied. Only on the main thread, because AppKit uses the
/// clipboard there too, and macOS comes there for a promised text. Two threads in it at once bring the app down.
@MainActor
final class Clipboard {
    /// A text that lies on the clipboard for one paste.
    final class Loan: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
        fileprivate let text: String
        /// How often the clipboard had changed by then.
        fileprivate var change: Int
        private let taken = DispatchSemaphore(value: 0)

        fileprivate init(_ text: String, change: Int) { (self.text, self.change) = (text, change) }

        /// macOS comes here when the first app wants the text, on the main thread.
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            item.setString(text, forType: type)
            taken.signal()
        }

        /// Whether an app takes the text. That can last, because it reads the clipboard only when it gets to the key.
        func isTaken(within seconds: Double) -> Bool { taken.wait(timeout: .now() + seconds) == .success }
    }

    private nonisolated(unsafe) let board: NSPasteboard
    private var loan: Loan?
    /// What the person had copied before the first loan, until it is given back.
    private var theirs: [NSPasteboardItem]?

    nonisolated init(_ board: NSPasteboard) { self.board = board }

    /// Keeps what the person has copied. False where macOS would ask them first whether it may be read, and for a password.
    func keep() -> Bool {
        // After the last dictation the clipboard is still ours, and theirs is kept already.
        if isOurs { return theirs != nil }
        (loan, theirs) = (nil, nil)
        guard board.accessBehavior == .alwaysAllow, board.types?.contains(.init("org.nspasteboard.ConcealedType")) != true else { return false }
        theirs = (board.pasteboardItems ?? []).map { old in
            // An item belongs to its board, so it takes a new one to put it back.
            let new = NSPasteboardItem()
            for type in old.types { old.data(forType: type).map { _ = new.setData($0, forType: type) } }
            return new
        }
        return true
    }

    func lend(_ text: String) -> Loan {
        // It is not for the person's other devices.
        let loan = Loan(text, change: board.prepareForNewContents(with: .currentHostOnly)), item = NSPasteboardItem()
        item.setDataProvider(loan, forTypes: [.string])
        // Clipboard managers leave alone what says this of itself.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.writeObjects([item])
        self.loan = loan
        return loan
    }

    /// From now on a paste finds nothing.
    func withdraw(_ loan: Loan) { loan.change = board.clearContents() }

    /// Does nothing when a newer text of ours lies there, because its own turn comes later, or when somebody has copied something since.
    func giveBack(_ old: Loan) {
        guard loan === old else { return }
        if let theirs, isOurs {
            board.clearContents()
            if !theirs.isEmpty { board.writeObjects(theirs) }
        }
        (loan, theirs) = (nil, nil)
    }

    /// Leaves a text there for the person, for as long as they like.
    func leave(_ text: String) {
        (loan, theirs) = (nil, nil)
        board.clearContents()
        board.setString(text, forType: .string)
    }

    /// Whether nobody has copied anything since. Some programs only write the same text again.
    private var isOurs: Bool {
        loan.map { board.changeCount == $0.change || theirs != nil && board.string(forType: .string) == $0.text } ?? false
    }
}
