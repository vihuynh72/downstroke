/// "New line" and "new paragraph", said between two full stops or commas, because nobody writes that.
enum Breaks {
    /// The text between them, and the break that comes behind each part.
    static func split(_ text: String) -> [(text: String, end: String)] {
        var parts: [(text: String, end: String)] = [], words: [Substring] = [], phrase: [Substring] = []
        let all = text.split(separator: " ")
        for (i, word) in all.enumerated() {
            phrase.append(word)
            guard ",.;:?!".contains(word.last!) || i == all.count - 1 else { continue }
            if let end = said[phrase.joined(separator: " ").lowercased().filter { $0.isLetter || $0 == " " }] {
                parts.append((words.joined(separator: " "), end))
                words = []
            } else { words += phrase }
            phrase = []
        }
        return parts + [(words.joined(separator: " "), "")]
    }

    private static let said = ["new line": "\n", "newline": "\n", "next line": "\n", "new paragraph": "\n\n", "next paragraph": "\n\n"]
}
