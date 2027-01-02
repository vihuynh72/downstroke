import Foundation

/// Finds the word that somebody meant whose thumbs were a little beside it.
public enum Repair {
    /// What is never meant as it stands, though a dictionary may know it.
    private static let always = ["i": "I", "im": "I'm", "ive": "I've", "cant": "can't", "wont": "won't", "dont": "don't", "thats": "that's", "alot": "a lot", "aswell": "as well", "infact": "in fact"]

    /// The word to write for `typed`. Nil when it stays. `isKnown` says whether it is in the dictionary, `guesses` come from there, the
    /// likeliest first, and `own` are the names and short forms of this person, by how they are typed.
    public static func meant(by typed: String, isKnown: Bool, own: [String: String], guesses: () -> [String]) -> String? {
        let small = typed.lowercased()
        // Somebody who knows a Will still means "will" when they type it.
        if let word = own[small], !isKnown || word.lowercased() != small { return word == typed ? nil : word }
        if let word = always[small] { return word == typed ? nil : word }
        guard !isKnown else { return nil }
        // Capitals in the middle are on purpose, and so is a word in nothing but capitals.
        guard typed.count > 1, typed.dropFirst().allSatisfy({ !$0.isUppercase }) else { return nil }
        let most = switch typed.count { case 2: 0.5; case 3, 4: 0.7; case 5...7: 1.0; default: 1.5 }
        let near = guesses().enumerated().map { (word: $1, cost: distance(from: small, to: $1.lowercased()) + 0.02 * Double($0)) }.filter { $0.cost <= most + 0.1 }
        guard let best = near.min(by: { $0.cost < $1.cost })?.word, best != typed else { return nil }
        return typed.first!.isUppercase ? best.prefix(1).uppercased() + best.dropFirst() : best
    }

    /// How many slips lie between two words. A key beside the right one, two letters the wrong way round and a letter too many are small ones.
    static func distance(from typed: String, to meant: String) -> Double {
        let a = Array(typed), b = Array(meant)
        var rows = [(0...b.count).map { j in (0..<j).reduce(0) { $0 + missing(b, $1) } }]
        for i in 1...max(1, a.count) where !a.isEmpty {
            var row = [Double(i) * 0.7]
            for j in 1...max(1, b.count) where !b.isEmpty {
                // A letter twice is a thumb that has hit it twice.
                let extra = i > 1 && a[i - 1] == a[i - 2] ? 0.5 : i == 1 ? 0.9 : 0.7
                var cost = min(rows[i - 1][j] + extra, row[j - 1] + missing(b, j - 1), rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : areBeside(a[i - 1], b[j - 1]) ? 0.5 : soundAlike(a[i - 1], b[j - 1]) ? 0.65 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { cost = min(cost, rows[i - 2][j - 2] + 0.5) }
                row.append(cost)
            }
            rows.append(row)
        }
        return rows.last!.last!
    }

    private static func missing(_ word: [Character], _ place: Int) -> Double {
        switch word[place] {
        case "'", "’": 0.1
        // Of two equal letters one is often left out, and seldom the space between two words.
        case let letter where place > 0 && word[place - 1] == letter: 0.4
        case " ": 0.6
        default: 0.7
        }
    }

    /// What people mix up when they do not know how a word is written.
    private static func soundAlike(_ a: Character, _ b: Character) -> Bool {
        "aeiouy".contains(a) && "aeiouy".contains(b)
    }

    private static let places: [Character: (x: Double, y: Double)] = {
        var places: [Character: (x: Double, y: Double)] = [:]
        for (y, (row, start)) in [("qwertyuiop", 0.0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)].enumerated() {
            for (x, letter) in row.enumerated() { places[letter] = (Double(x) + start, Double(y)) }
        }
        return places
    }()

    private static func areBeside(_ a: Character, _ b: Character) -> Bool {
        guard let a = places[a], let b = places[b] else { return false }
        return hypot(a.x - b.x, a.y - b.y) < 1.2
    }
}
