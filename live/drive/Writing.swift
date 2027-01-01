import AppKit
import Carbon.HIToolbox

// One field, and all that can happen while somebody dictates into it.

/// Puts the cursor between two letters with the mouse, as a person does.
func clickBefore(_ location: Int) {
    guard let rect = place(of: location) else { return note("       nobody says where letter \(location) stands") }
    click(CGPoint(x: rect.minX + 0.5, y: rect.midY))
}

/// What has become of a text that was not written.
func checkLeft(_ kept: Kept?, _ line: String, bar said: [String]) {
    check("the text is on the clipboard", clipboard() == kept?.text, clipboard().debugDescription)
    check("the bar says why", said.contains { $0.contains(line) }, said.joined(separator: " > "))
}

/// A sentence in the middle of another one, and one instead of what is selected.
func middle() {
    let text = "We have to buy bread tomorrow. Then we clean the kitchen."
    textEdit(text)
    clickBefore(text.distance(from: text.startIndex, to: text.range(of: " tomorrow")!.lowerBound))
    note("       the cursor is at \(caret().map { "\($0.location), \($0.length) selected" } ?? "nowhere")")
    dictate("And some fresh butter.")
    clickBefore(field().utf16.count - 1); chord(kVK_RightArrow)
    dictate("Call me when you are done.")
    // Two clicks choose a word.
    if let at = field().range(of: "kitchen"), let rect = place(of: field().distance(from: field().startIndex, to: at.lowerBound) + 2) { click(CGPoint(x: rect.midX, y: rect.midY), times: 2) }
    note("       chosen: \(focus().flatMap { ax($0, kAXSelectedTextAttribute) as? String } ?? "nothing")")
    dictate("The garage.")
    picture("in the middle")
}

/// Two presses: it goes on listening until the next one.
func free() {
    textEdit()
    talk("The red boat is in the harbour.", .twice) { length in
        wait(length + 1.5)
        check("the bar shows that it goes on", barWords().hasPrefix("Listening"), barWords())
        picture("free hands", bar?.rect.insetBy(dx: -20, dy: -6))
        // Nothing of it is for the dictation: arrows alone, and a letter.
        tap(kVK_LeftArrow, arrowFlag); tap(kVK_RightArrow, arrowFlag); wait(0.5)
        check("arrows do not end it", barWords().hasPrefix("Listening"), barWords())
        wait(say("The blue one is still on the lake.") + 0.3)
    }
    let before = history().count
    until(120) { field() != "" }; until(5) { history().count > before }
    note("       written: \(field().debugDescription)")
    check("both sentences are there", ["harbour", "harbor"].contains { field().contains($0) } && field().contains("lake"))

    // Fn with an arrow is a shortcut, which is not meant for the dictation.
    textEdit()
    talk("The green door is open.", .twice) { length in
        wait(length + 0.8)
        fn(true); wait(0.08); tap(kVK_Home, fnFlag | arrowFlag); wait(0.05); fn(false); wait(0.6)
        check("Fn and an arrow do not end it", barWords().hasPrefix("Listening"), barWords())
        guard barWords().hasPrefix("Listening") else { return }
        wait(say("Nobody has closed it.") + 0.3)
    }
    until(120) { field() != "" }; wait(2)
    note("       written: \(field().debugDescription)")
    until(60) { barWords() == "" }

    // A shortcut alone must not write anything.
    textEdit("one two")
    for _ in 0..<5 { fn(true); wait(0.06); tap(kVK_End, fnFlag | arrowFlag); wait(0.04); fn(false); wait(0.4) }
    wait(1)
    check("Fn and an arrow alone do nothing", field() == "one two" && barWords() == "", field().debugDescription + " " + barWords())
}

func escape() {
    _ = watch.take()
    textEdit()
    copy("what I had copied")
    var before = history().count
    begin(.hold); wait(0.25); wait(say("This is something that I do not want to write after all.")); tap(kVK_Escape, fnFlag); wait(0.3)
    check("the bar is gone at once", barWords() == "", barWords())
    fn(false)
    until(60) { history().count > before }; wait(1)
    check("nothing was written", field() == "", field().debugDescription)
    check("a longer one is in the history", history().count == before + 1, history().last?.text ?? "")
    check("the clipboard is as it was", clipboard() == "what I had copied", clipboard())

    before = history().count
    begin(.hold); wait(0.25); wait(say("No.")); tap(kVK_Escape, fnFlag); wait(0.1); fn(false); wait(6)
    check("a short one leaves nothing", field() == "" && history().count == before, "\(history().count - before) new")

    before = history().count
    talk("This one is on its way already when I stop it."); wait(0.05)
    note("       the bar: \(barWords())")
    tap(kVK_Escape); until(60) { history().count > before }; wait(2.5)
    check("one that was on its way is not written", field() == "", field().debugDescription)
    check("  but it is in the history", history().count == before + 1, history().last?.text ?? "")
    check("  and the bar is gone", barWords() == "", barWords())
    check("the clipboard is as it was", clipboard() == "what I had copied", clipboard())

    begin(.twice); wait(0.25); wait(say("These are free hands.")); tap(kVK_Escape); wait(0.5)
    check("Escape ends free hands", barWords() == "", barWords()); wait(5)
    dictate("After all of that it still works.")
}

/// Somebody goes to another window before the text is there.
func elsewhere() {
    _ = watch.take()
    textEdit()
    let note1 = field()
    let before = history().count
    talk("This belongs into the first window.")
    textEdit("another window ")
    until(90) { history().count > before }; until(20) { barWords().contains("clipboard") }
    picture("went to another window")
    wait(2)
    checkLeft(history().last, "clipboard", bar: watch.take())
    check("it is not in the other window", field() == "another window ", field().debugDescription)
    _ = note1
    until(8) { barWords() == "" }
    // And another app.
    textEdit()
    let second = history().count
    talk("This belongs into the editor and not into the Finder.")
    run("/usr/bin/open", ["-a", "Finder", "/"])
    until(90) { history().count > second }; until(20) { barWords().contains("clipboard") }; wait(1)
    checkLeft(history().last, "clipboard", bar: watch.take())
    picture("went to another app")
}

/// The left Control and Command write the last text once more.
func again() {
    textEdit()
    copy("what I had copied")
    dictate("The meeting is on Thursday.")
    wait(2)
    let once = field()
    func pair() { control(true); wait(0.05); turn(55, controlFlag | commandFlag); wait(0.08); turn(55, controlFlag); wait(0.03); control(false) }
    pair(); until(10) { field() != once }; wait(1.5)
    note("       written: \(field().debugDescription)")
    check("it stands there twice", plain(field()).components(separatedBy: "the meeting is on thursday").count == 3)
    checkClipboard("what I had copied")
    textEdit("In another window: ")
    chord(kVK_RightArrow)
    pair(); until(10) { field() != "In another window: " }; wait(1)
    note("       written: \(field().debugDescription)")
}

/// A minute and a half with pauses. Nothing may be missing and nothing may be there twice.
func long() {
    textEdit()
    let parts = [
        "In the morning I walk to the old harbour and look at the boats.", "There are nine of them, and the smallest one belongs to my uncle.",
        "He paints it every spring, this year in yellow.", "After that I buy bread and cheese at the market, because the shop is closed on Monday.",
        "The woman at the counter knows my name, and she always asks about the dog.", "He is fourteen years old and does not like stairs any more.",
        "On the way back I stop at the library.", "I have to return three books, one about birds, one about bridges and one that I have never opened.",
        "At noon the sun comes out, and the square fills with people.", "A man plays the violin, two children dance, and somebody drops a bottle of water.",
        "In the afternoon I write letters, answer the phone and water the plants on the balcony.", "The tomatoes are red now, but the beans need another week.",
        "Later my sister comes by with a cake.", "We sit in the kitchen, talk about the journey to the mountains, and make a list of what we need.",
        "Two ropes, a good map, warm socks and enough coffee for six days.", "When it gets dark we light the small lamp and play cards until ten.",
        "Then she drives home, and I read one more chapter before I fall asleep.",
    ]
    let text = parts.enumerated().map { $1 + " [[slnc \([700, 300, 1800, 500, 1000, 400, 2500][$0 % 7])]]" }.joined(separator: " ")
    note("       it lasts \(Int(Double(try! Data(contentsOf: voice(text)).count) / 44_100)) s")
    let before = history().count
    talk(text, .twice)
    let up = now()
    until(300) { field() != "" }
    note(String(format: "       it came %.2f s after the key", now() - up)); wait(2)
    until(10) { history().count > before }
    compare(field(), with: parts.joined(separator: " "))
    note("       written: \(field())")
    picture("a long one")
}

/// Which words are missing, and which are too many.
func compare(_ written: String, with said: String) {
    let (a, b) = (plain(said).split(separator: " "), plain(written).split(separator: " "))
    let change = b.difference(from: a)
    func list(_ all: [CollectionDifference<Substring>.Change]) -> String { all.map { if case .insert(let i, let w, _) = $0 { "\(w)@\(i)" } else if case .remove(let i, let w, _) = $0 { "\(w)@\(i)" } else { "" } }.joined(separator: " ") }
    note("       \(a.count) words said, \(b.count) written; missing: \(list(change.removals)); more: \(list(change.insertions))")
    check("nearly all words are there, and none too many", change.removals.count * 12 < a.count && change.insertions.count * 12 < a.count)
}
