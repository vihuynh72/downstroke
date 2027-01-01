/// The recognizer of iOS begins anew after a pause, and then it gives only what was said since. This keeps all of it.
struct Utterances {
    private var earlier: [String] = []
    private var now = ""

    var text: String { (earlier + [now]).filter { !$0.isEmpty }.joined(separator: " ") }

    /// `text` is what it has understood so far, and `isOver` says that it will not change any more.
    mutating func hear(_ text: String, isOver: Bool) {
        // Some versions give everything from the beginning again.
        if let first = earlier.first, text.lowercased().hasPrefix(first.prefix(20).lowercased()) { earlier = [] }
        // What it only corrects stays about as long, and begins the same way.
        if text.count < now.count / 2, text.split(separator: " ").first?.lowercased() != now.split(separator: " ").first?.lowercased() { earlier.append(now) }
        now = text
        if isOver {
            earlier.append(now)
            now = ""
        }
    }
}
