import AppKit
import Carbon.HIToolbox

// The rules about which field a text goes to, which key counts when, what Scribe may replace, and the names.

/// Where the middle of a field of the page lies on the screen.
private func spot(_ id: String) -> CGPoint {
    let all = web("(() => { const r = $('\(id)').getBoundingClientRect(); return [screenX + r.x + r.width / 2, screenY + outerHeight - innerHeight + r.y + r.height / 2].join() })()").split(separator: ",").compactMap { Double($0) }
    return all.count == 2 ? CGPoint(x: all[0], y: all[1]) : .zero
}

func fieldsInChrome() { fields("Google Chrome", ["--no-first-run", "--no-default-browser-check", "--user-data-dir=/tmp/chrome-live"]) }
func fieldsInSafari() { fields("Safari", []) }

/// A text goes only into the field in which the key went up.
func fields(_ app: String, _ arguments: [String]) {
    serve()
    run("/usr/bin/open", ["-a", app] + (arguments.isEmpty ? [] : ["--args"] + arguments) + ["http://127.0.0.1:8123/?tab=1"])
    if !until(60, { web("document.title") == "Fields 1" }) { return check("the page comes", false) }
    until(10) { front() == app }; wait(2); copy("what I had copied")
    for id in ["t", "m"] {
        note("   -- \(id): a click into another field of the same page, before the text is there")
        _ = web("begin('\(id)')"); wait(0.3); click(spot(id)); wait(0.3); _ = watch.take()
        var before = history().count
        talk("This belongs into the first field."); wait(0.05); click(spot("i"))
        until(60) { history().count > before }; wait(2)
        let said = watch.take()
        note("       first \(web("text('\(id)')").debugDescription), other \(web("text('i')").debugDescription), the keyboard is in \(web("document.activeElement.id || document.activeElement.className")), bar \(said)")
        check("it is not in the other field", web("text('i')") == "", web("text('i')"))
        checkLeft(history().last, "somewhere else", bar: said); until(8) { barWords() == "" }
        guard id == "t" else { continue }
        note("   -- the page builds its field anew by itself")
        copy("what I had copied"); _ = web("begin('t', 'Hello. ')"); wait(0.4); before = history().count
        talk("The field is a new one now."); _ = web("(() => { const old = $('t'), one = old.cloneNode(true); one.value = old.value; old.replaceWith(one); one.focus(); one.setSelectionRange(7, 7) })()")
        until(60) { history().count > before }; wait(2)
        note("       it holds \(web("text('t')").debugDescription), bar \(watch.take())"); check("the text stands in the new one", web("text('t')").contains("new one now"))
        until(8) { barWords() == "" }
    }
    note("   -- a click on the bar with free hands leaves the field alone")
    _ = web("begin('t')"); wait(0.3); begin(.twice); wait(0.3); wait(say("A click ends this one.") + 0.2)
    if let rect = bar?.rect { click(CGPoint(x: rect.midX, y: rect.midY)) }
    until(60) { web("text('t')") != "" }; wait(0.5); note("       it holds \(web("text('t')").debugDescription)"); check("the text stands there", web("text('t')").contains("click ends"))
}

/// Two tabs of a terminal share a window.
func tabs() {
    run("/usr/bin/open", ["-a", "Terminal", "live/reader.command"]); until(30) { front() == "Terminal" && field().contains("It reads lines") }; wait(1)
    chord(kVK_ANSI_T); wait(2.5); note("       a second tab shows \(field().suffix(60).debugDescription)"); let other = field()
    copy("what I had copied"); _ = watch.take(); let before = history().count
    talk("This belongs into the second tab."); wait(0.05)
    turn(kVK_Control, controlFlag); tap(kVK_Tab, controlFlag); turn(kVK_Control, 0)
    until(60) { history().count > before }; wait(2); picture("two tabs of a terminal")
    note("       now in front: \(field().suffix(80).debugDescription), bar \(watch.take()), clipboard \(clipboard().debugDescription)")
    check("it is another tab", field() != other); check("nothing came into it", !field().contains("belongs"))
}

/// Control counts only together with Fn or soon after it.
func slips() {
    shell("mkdir -p ~/.local/bin && cp live/claude ~/.local/bin/claude && chmod +x ~/.local/bin/claude")
    textEdit(); _ = watch.take()
    note("   -- Control after a second and a half")
    dictate("Water the plants and close the window.", press: { length in wait(1.5); control(true, with: fnFlag); wait(0.12); control(false, with: fnFlag); wait(max(0, length - 1.6)) }); wait(1)
    check("it stays a dictation", field().contains("close the window") && !watch.take().contains { $0.contains("Scribe") }, field())
    note("   -- Control after six tenths")
    textEdit(); dictate("Tell Nina that I am late.", press: { length in wait(0.35); control(true, with: fnFlag); wait(0.5); control(false, with: fnFlag); wait(max(0, length - 0.85)) }); wait(1)
    check("it is Scribe", field().contains("ten minutes late"), field())
    note("   -- both touched, then only Fn held")
    textEdit(); fn(true); wait(0.03); control(true, with: fnFlag); wait(0.08); control(false, with: fnFlag); wait(0.02); fn(false); wait(0.12)
    dictate("The window is closed."); wait(1); check("it is a dictation", field().contains("window is closed"), field())
    note("   -- a shortcut with Control while the hands are free")
    textEdit(); begin(.twice); wait(0.3); let length = say("The cat sleeps on the chair all day."); wait(length * 0.5); chord(kVK_ANSI_B, kVK_Control, controlFlag); wait(length * 0.5 + 0.2); end(.twice)
    until(60) { field() != "" }; wait(1); check("it stays a dictation", field().contains("cat sleeps"), field())
}

/// Free hands end by themselves after a quarter of an hour.
func quarter() {
    textEdit(); let before = history().count
    begin(.twice); wait(0.3); wait(say("Somebody is called away now."))
    let start = now(); _ = until(16 * 60) { barWords() == "" }
    note(String(format: "       the bar went away after %.0f s", now() - start)); wait(60)
    note("       in the history \(history().dropFirst(before).map { "\($0.text), \($0.seconds) s" }), written \(field().debugDescription), the bar \(watch.take())")
    check("it ended by itself, into the history", history().count > before && now() - start < 16 * 60)
}

/// Scribe puts a new version only in the place of the words that were selected.
func replacing() {
    shell("mkdir -p ~/.local/bin && cp live/claude ~/.local/bin/claude && chmod +x ~/.local/bin/claude")
    let text = "Dear all. We would like to let you know that the meeting is moved to five. Regards."
    func select() {
        textEdit(text); guard let first = place(of: 10), let last = place(of: 74) else { return }
        let (a, b) = (CGPoint(x: first.minX + 1, y: first.midY), CGPoint(x: last.minX - 1, y: last.midY))
        for (type, at) in [(CGEventType.mouseMoved, a), (.leftMouseDown, a), (.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: a.y)), (.leftMouseDragged, b), (.leftMouseUp, b)] {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); wait(0.08)
        }
        note("       selected: \(focus().flatMap { ax($0, kAXSelectedTextAttribute) as? String } ?? "nothing")")
    }
    note("   -- what is selected"); select(); dictate("Make it shorter.", .scribe); wait(1)
    check("only that was replaced", field() == "Dear all. See you at five. Regards.", field())
    chord(kVK_ANSI_Z); wait(0.6); check("one undo brings it back", field() == text, field())
    note("   -- somebody clicks elsewhere meanwhile"); select(); talk("Make it shorter.", .scribe); wait(0.1); clickBefore(2)
    until(60) { field() != text }; wait(1); check("the same words are replaced all the same", field() == "Dear all. See you at five. Regards.", field())
    note("   -- somebody changes the words meanwhile"); select(); _ = watch.take(); talk("Make it shorter.", .scribe); wait(0.1); clickBefore(20); write("x"); until(30) { barWords().contains("clipboard") }; wait(0.5)
    picture("the selection is gone"); note("       it holds \(field().debugDescription), bar \(watch.take()), clipboard \(clipboard().debugDescription)"); check("nothing else is touched", field().hasPrefix("Dear all.") && field().hasSuffix("Regards.") && !field().contains("See you"), field())
    until(8) { barWords() == "" }
    note("   -- it takes more than ten seconds, and somebody writes meanwhile"); textEdit(); _ = watch.take(); talk("This is a very slow one.", .scribe); wait(3); write("I go on "); until(40) { barWords().contains("clipboard") }; wait(0.5)
    picture("it took too long"); note("       it holds \(field().debugDescription), bar \(watch.take()), clipboard \(clipboard().debugDescription)"); check("it does not drop into it", field() == "I go on ", field())
}

/// The names that somebody uses: written wrong, learned from one correction, and their page in the panel.
func names() {
    let list = home.appending(path: "words.txt"); func words() -> String { (try? String(contentsOf: list, encoding: .utf8)) ?? "<no file>" }
    let before = words(); note("       the list before: \(before.debugDescription)"); textEdit()
    note("   -- a name that is put right by hand")
    dictate("I talked to Marisol about the boat."); wait(0.5)
    if let at = field().range(of: "Marisol"), let rect = place(of: field().distance(from: field().startIndex, to: at.lowerBound) + 3) {
        click(CGPoint(x: rect.midX, y: rect.midY), times: 2); wait(0.2); _ = watch.take(); write("Marizol"); wait(6)
        note("       it holds \(field().debugDescription), bar \(watch.take()), list \(words().debugDescription)"); check("it is learned", words().contains("Marizol"), words())
    } else { note("       it has heard another name: \(field())") }
    chord(kVK_RightArrow); dictate("Marisol has the keys."); wait(1); check("from then on it is right", field().contains("Marizol has the keys"), field())
    note("   -- the page with the names")
    openPanel(); chord(kVK_ANSI_Comma); wait(0.6); picture("the settings", panel?.rect); note("       \(panelWords().filter { $0.count > 2 })")
    if let window = (ax(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement])?.first(where: { all(in: $0).contains { $0.contains("Names") } }), let row = button("Names", in: window) { AXUIElementPerformAction(row, kAXPressAction as CFString); wait(0.8) }
    picture("the names", panel?.rect); note("       \(panelWords())")
    write("Veedra"); wait(0.5); picture("a new name", panel?.rect); tap(kVK_Return); wait(0.6); picture("it is added", panel?.rect); check("the new name is on the list", words().contains("Veedra"), words())
    tap(kVK_DownArrow); chord(kVK_Delete); wait(0.5); picture("one is taken away", panel?.rect); chord(kVK_ANSI_Z); wait(0.5); picture("and back", panel?.rect)
    tap(kVK_Escape); wait(0.3); tap(kVK_Escape); wait(0.3); if panel != nil { tap(kVK_Escape) }; wait(0.5); check("Escape leads out", panel == nil); note("       the list: \(words().debugDescription)")
}

private func all(in window: AXUIElement) -> [String] { words(in: window, depth: 14) }
private func button(_ name: String, in node: AXUIElement, depth: Int = 14) -> AXUIElement? {
    if ax(node, kAXRoleAttribute) as? String == kAXButtonRole, [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { ax(node, $0) as? String == name }) { return node }
    return depth == 0 ? nil : children(node).lazy.compactMap { button(name, in: $0, depth: depth - 1) }.first
}
