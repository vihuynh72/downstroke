/// The recognizer of iOS begins anew after a pause, and then it gives only what was said since. This keeps all of it.
struct Utterances {
    private var earlier: [String]
    private var now = ""

    /// `before` is what was said before somebody stopped for a while.
    init(after before: String = "") { earlier = before.isEmpty ? [] : [before] }

    var text: String { (earlier + [now]).filter { !$0.isEmpty }.joined(separator: " ") }

    /// What was understood so far stays as it is.
    mutating func close() {
        if !now.isEmpty { earlier.append(now) }
        now = ""
    }

    /// `text` is what it has understood so far, and `isOver` says that it will not change any more.
    mutating func hear(_ text: String, isOver: Bool) {
        // At the very end it gives the last part once more, all at once. Somebody who says it twice is heard word by word.
        if isOver, now.isEmpty, text == earlier.last { return }
        // Some versions give everything from the beginning again.
        if let first = earlier.first, first.count > 10, text.lowercased().hasPrefix(first.prefix(20).lowercased()) { earlier = [] }
        // What it only corrects stays about as long, and begins the same way.
        if text.count < now.count / 2, text.split(separator: " ").first?.lowercased() != now.split(separator: " ").first?.lowercased() { earlier.append(now) }
        now = text
        if isOver { close() }
    }
}
