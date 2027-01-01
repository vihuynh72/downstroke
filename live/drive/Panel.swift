import AppKit
import Carbon.HIToolbox

// The app once more: the panel with the texts, and how the app ends.

func openPanel() {
    run("/usr/bin/open", [theApp.path])
    check("the panel comes", until(8) { panel != nil })
    wait(0.8)
}

/// What can be read in the panel.
func panelWords() -> [String] {
    for window in ax(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
        var size = CGSize.zero
        if let value = ax(window, kAXSizeAttribute), AXValueGetValue(value as! AXValue, .cgSize, &size), size.height == 490 { return words(in: window, depth: 14) }
    }
    return []
}

func panelCase() {
    textEdit()
    copy("what I had copied")
    if history().count < 3 { for text in ["The garden needs water.", "We leave at seven on Sunday.", "My brother has found the map."] { dictate(text); wait(1.5) } }
    textEdit("here I write ")
    chord(kVK_RightArrow)
    let all = history()
    openPanel()
    picture("the panel", panel?.rect.insetBy(dx: -20, dy: -20))
    picture("the panel on the screen")
    let shown = panelWords()
    note("       it shows \(shown.prefix(12))")
    check("the newest text is there", shown.contains { $0.contains(all.last!.text) }, all.last!.text)

    write("garden"); wait(0.8)
    picture("looking for garden", panel?.rect)
    note("       garden: \(panelWords().filter { $0.count > 12 }.prefix(5))")
    tap(kVK_Return); wait(0.3); picture("after Return"); wait(1.2)
    check("the panel has gone", panel == nil)
    check("the text is on the clipboard", clipboard().contains("garden"), clipboard())
    write("again"); wait(0.3)
    check("the app in front has the keyboard again", field() == "here I write again", "\(front()): \(field().debugDescription)")

    openPanel(); tap(kVK_Escape); wait(0.6)
    check("Escape closes it", panel == nil)
    write(" and again"); wait(0.3)
    check("the app in front has the keyboard again", field() == "here I write again and again", "\(front()): \(field().debugDescription)")

    note("   -- dictating into the search field")
    openPanel(); _ = watch.take()
    // What another program is told about the field that has the keyboard.
    let its = AXUIElementCreateApplication(pid), holder = node(ax(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute))
    var who: pid_t = 0; if let holder { AXUIElementGetPid(holder, &who) }
    let it = node(ax(its, kAXFocusedUIElementAttribute))
    let role: String = it.flatMap { ax($0, kAXRoleAttribute) as? String } ?? "not told", said: [String] = it.map { words(in: $0, depth: 0) } ?? []
    let owner: String = NSRunningApplication(processIdentifier: who)?.localizedName ?? "nobody"
    note("       in front \(front()), the keyboard belongs to \(owner), its field is \(role) \(said)")
    for window in ax(its, kAXWindowsAttribute) as? [AXUIElement] ?? [] { let isFocused = ax(window, kAXFocusedAttribute) as? Bool ?? false; note("       a window: \(ax(window, kAXTitleAttribute) as? String ?? ""), focused \(isFocused)") }
    let before = history().count
    talk("Garden."); until(60) { history().count > before }; wait(3)
    let told = watch.take(), isOnClipboard = told.contains { $0.contains("clipboard") }
    check("it is written into the search field", !isOnClipboard, told.joined(separator: " > "))
    picture("dictated into the search field", panel?.rect); picture("dictated into the search field, the screen")
    note("       the panel: \(panel == nil ? "gone" : "there"), it shows \(panelWords().prefix(6)), bar \(watch.take()), TextEdit \(field().debugDescription)")
    if panel != nil { tap(kVK_Escape); wait(0.5); if panel != nil { tap(kVK_Escape) } }; wait(0.5)

    note("   -- by a click on the sign in the menu bar")
    if let extras = node(ax(AXUIElementCreateApplication(pid), "AXExtrasMenuBar")), let sign = children(extras).first, let at = ax(sign, kAXPositionAttribute), let size = ax(sign, kAXSizeAttribute) {
        var point = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(at as! AXValue, .cgPoint, &point); AXValueGetValue(size as! AXValue, .cgSize, &extent)
        note("       the sign is at \(point), \(extent)")
        click(CGPoint(x: point.x + extent.width / 2, y: point.y + extent.height / 2)); until(3) { panel != nil }; wait(0.6)
        check("a click opens it", panel != nil); picture("opened by a click", panel?.rect.insetBy(dx: -30, dy: -30))
        tap(kVK_DownArrow); tap(kVK_Space); wait(0.8); picture("one is opened", panel?.rect)
        chord(kVK_ANSI_Comma); wait(0.6); picture("the settings", panel?.rect)
        click(CGPoint(x: point.x + extent.width / 2, y: point.y + extent.height / 2)); wait(0.8)
        check("and another click closes it", panel == nil)
    } else { check("the sign is in the menu bar", false) }
    wait(0.5)
    dictate("The keyboard is back in the editor.")
}

// MARK: - Scribe

func scribe() {
    shell("mkdir -p ~/.local/bin && cp live/claude ~/.local/bin/claude && chmod +x ~/.local/bin/claude")
    let log = URL.homeDirectory.appending(path: "claude.log")
    defer { shell("cp ~/claude.log '\(out.path)/claude.log'") }
    textEdit()
    copy("what I had copied")
    note("   -- write")
    dictate("Tell Nina that I am ten minutes late but I have the tickets.", .scribe); wait(1)
    check("it is written", field() == "I'll be ten minutes late, but I have the tickets.", field().debugDescription)
    checkClipboard("what I had copied")

    note("   -- change the last text")
    dictate("Make it shorter.", .scribe); wait(1)
    check("the last text is replaced", field() == "See you at five.", field().debugDescription)

    note("   -- change what is selected")
    textEdit("Dear all. The meeting is moved to five in the afternoon. Regards.")
    if let first = place(of: 10), let last = place(of: 55) {
        // With the mouse, from one end to the other.
        let (a, b) = (CGPoint(x: first.minX + 1, y: first.midY), CGPoint(x: last.maxX, y: last.midY))
        for (type, at) in [(CGEventType.mouseMoved, a), (.leftMouseDown, a), (.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: a.y)), (.leftMouseDragged, b), (.leftMouseUp, b)] {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); wait(0.08)
        }
    }
    note("       selected: \(focus().flatMap { ax($0, kAXSelectedTextAttribute) as? String } ?? "nothing")")
    dictate("Make this shorter.", .scribe); wait(1)
    check("only that was replaced", field() == "Dear all. See you at five. Regards." || field() == "Dear all. See you at five.Regards.", field().debugDescription)

    note("   -- an answer")
    textEdit("The word is dinghy.")
    _ = watch.take()
    let before = history().count
    talk("What does dinghy mean?", .scribe)
    until(60) { barWords().contains("small boat") }; wait(0.5)
    picture("an answer"); check("the answer is in the bar", barWords().contains("small boat"), barWords())
    check("the text stays as it is", field() == "The word is dinghy.", field().debugDescription)
    let card = bar?.rect; wait(1); tap(kVK_Escape); wait(0.5)
    check("Escape takes it away", barWords() == "", "\(barWords()), it was \(String(describing: card))")
    check("it is in the history", history().count == before + 1 && history().last?.isScribe == true, history().last?.text ?? "")
    talk("What does dinghy mean?", .scribe); until(60) { barWords().contains("small boat") }; wait(0.5)
    if let card = bar?.rect { click(CGPoint(x: card.midX, y: card.midY)); wait(0.4); check("a click takes it away", barWords() == "", barWords()) }
    note("       in front: \(front())")

    note("   -- while it writes")
    textEdit(); _ = watch.take()
    talk("This is a slow one.", .scribe); wait(2.5); picture("Scribe is writing", bar?.rect.insetBy(dx: -20, dy: -6)); tap(kVK_Escape); wait(7)
    check("Escape stops it", field() == "" && barWords() == "", "\(field().debugDescription) \(barWords())")

    note("   -- locked with two presses")
    dictate("Write him that I am late.", .scribeTwice); wait(1)
    check("it is written", field().contains("ten minutes late"), field().debugDescription)

    note("   -- a list in a terminal")
    run("/usr/bin/open", ["-a", "Terminal", "live/reader.command"]); until(20) { front() == "Terminal" && field().contains("It reads lines") }; wait(1)
    talk("Write the list of what we need.", .scribe); until(60) { field().contains("lemons") }; wait(2)
    note("       now: \(field().split(separator: "\n").suffix(5).joined(separator: " ⏎ "))")
    check("nothing was sent", !field().contains("GOT"))
    picture("a list in a terminal")

    note("   -- without Claude Code")
    shell("rm ~/.local/bin/claude; pkill -f local/bin/claude"); textEdit(); _ = watch.take(); wait(1)
    let last = history().count
    talk("Tell him that I am late.", .scribe); until(60) { history().count > last }; until(30) { !barWords().isEmpty && !barWords().contains("Writing") }; wait(0.5)
    picture("without Claude Code"); note("       bar \(watch.take()), field \(field().debugDescription), clipboard \(clipboard().debugDescription)")
    note("       what it was asked: \((try? String(contentsOf: log, encoding: .utf8))?.count ?? 0) letters")
}
