import Foundation

/// Gives a mail its lines: the greeting and the closing for themselves, if somebody has said them, and paragraphs.
enum Letter {
    static func laidOut(_ text: String) -> String {
        // A line that somebody has ended themselves stands between the words.
        let all = text.replacing("\n", with: " \n ").split(separator: " ").map(String.init), places = all.indices.filter { all[$0] != "\n" }, words = places.map { all[$0] }
        let greeted = words.prefix(greeting(of: words)), (count, bye) = closing(of: Array(words.dropFirst(greeted.count)), to: greeted.map(plain))
        let start = greeted.isEmpty ? 0 : places[greeted.count - 1] + 1, end = count == 0 ? all.count : places[places.count - count]
        let body = all[start..<end].drop { $0 == "\n" }.reversed().drop { $0 == "\n" }.reversed()
        // Whoever says where the lines end gets no other ones.
        var lines = body.contains("\n") ? [body.joined(separator: " ").replacing(#/ ?\n ?/#, with: "\n")] : paragraphs(of: Array(body))
        if let first = lines.first { lines[0] = first.prefix(1).uppercased() + first.dropFirst() }
        let hello = greeted.map { $0.hasSuffix(",") ? String($0.dropLast()) : $0 }.joined(separator: " ")
        return ([hello.isEmpty || hello.hasSuffix("!") ? hello : hello.trimmingCharacters(in: .punctuationCharacters) + ","] + lines + [bye]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func plain(_ word: String) -> String { word.lowercased().filter(\.isLetter) }
    private static func isEnd(_ word: String) -> Bool { ",.!?:;".contains(word.last!) && !["Mr.", "Mrs.", "Ms.", "Dr.", "Prof."].contains(word) }
    private static func isLarge(_ word: String) -> Bool { word.first!.isUppercase && plain(word) != "i" && !word.hasPrefix("I'") }

    /// How many words greet somebody: "Hi Sam," and "Good morning everyone."
    private static func greeting(of words: [String]) -> Int {
        var count = words.first.map { ["hi", "hello", "hey", "dear"].contains(plain($0)) } == true ? 1
            : words.count > 1 && plain(words[0]) == "good" && ["morning", "afternoon", "evening"].contains(plain(words[1])) ? 2 : 0
        guard count > 0 else { return 0 }
        // "Hi, Professor Lee."
        let named = words.dropFirst(count).prefix(4).prefix(while: isLarge), name = named.firstIndex(where: isEnd).map { $0 - count + 1 } ?? 0
        if isEnd(words[count - 1]), name > 0 { return count + name }
        let shortest = count
        while count < words.count, !isEnd(words[count - 1]), isLarge(words[count]) || ["everyone", "everybody", "all", "team", "there", "both", "folks", "and", "or"].contains(plain(words[count])) { count += 1 }
        while ["and", "or"].contains(words[count - 1]) { count -= 1 }
        // "Good evening" can also be what a sentence is about.
        return isEnd(words[count - 1]) || count > shortest ? count : 0
    }

    /// The last words that say goodbye, with a name or without, and how many they were: "Best, Sam". "Thanks Sam" and "Thanks, Sam" can also
    /// be said to Sam, and then they stay in one line.
    private static func closing(of words: [String], to greeted: [String]) -> (count: Int, text: String) {
        for names in stride(from: min(3, words.count - 1), through: 0, by: -1) where words.suffix(names).allSatisfy(isLarge) && !words.suffix(names).dropLast().contains(where: isEnd) {
            let rest = words.dropLast(names)
            for count in stride(from: min(5, rest.count), through: 1, by: -1) {
                let phrase = rest.suffix(count), before = rest.dropLast(count).last
                guard goodbyes.contains(phrase.map(plain).joined(separator: " ")), before.map({ ".?!".contains($0.last!) }) ?? true, !phrase.dropLast().contains(where: isEnd) else { continue }
                let said = phrase.joined(separator: " "), bare = said.trimmingCharacters(in: .punctuationCharacters), isThanks = plain(said).contains("thank")
                guard names > 0 else { return (count, isThanks ? said : bare + ",") }
                let name = words.suffix(names).joined(separator: " ")
                if isThanks, !isEnd(phrase.last!) || words.suffix(names).contains(where: { greeted.contains(plain($0)) }) { return (count + names, "\(said) \(name)") }
                return (count + names, (said.hasSuffix("!") ? said : bare + ",") + "\n" + name.trimmingCharacters(in: [".", ",", "!"]))
            }
        }
        return (0, "")
    }

    private static let goodbyes: Set = ["best", "regards", "best regards", "kind regards", "warm regards", "with kind regards", "best wishes", "all the best", "sincerely", "yours sincerely",
                                        "sincerely yours", "yours truly", "respectfully", "cheers", "thanks", "thank you", "many thanks", "thanks again", "thank you again", "thanks so much",
                                        "thank you so much", "thank you very much", "thanks a lot", "thanks in advance", "thank you in advance", "talk soon", "talk to you soon", "see you soon",
                                        "take care", "have a great day", "have a nice day", "have a good day", "have a nice weekend", "have a great weekend"]

    /// A new one where something else begins, or once one has grown long. A short mail stays in one piece.
    private static func paragraphs(of words: [String]) -> [String] {
        let sentences = words.reduce(into: [[String]]()) { all, word in
            if let before = all.last?.last, !".?!".contains(before.last!) || word.first!.isLowercase { all[all.count - 1].append(word) } else { all.append([word]) }
        }
        var paragraphs: [[String]] = []
        for sentence in sentences {
            let text = sentence.joined(separator: " ").lowercased(), isNew = starts.contains(where: text.hasPrefix)
            if let last = paragraphs.last, words.count < 50 || !isNew && last.count + sentence.count <= 70 { paragraphs[paragraphs.count - 1] += sentence } else { paragraphs.append(sentence) }
        }
        return paragraphs.map { $0.joined(separator: " ") }
    }

    private static let starts = ["also,", "another thing", "one more thing", "the other thing", "by the way", "on another note", "separately,", "anyway,", "besides that", "in addition", "regarding ", "as for ",
                                 "finally,", "lastly,", "second,", "secondly,", "third,", "apart from that", "other than that", "please let me know", "let me know", "looking forward", "i look forward", "if you have any questions"]
}
