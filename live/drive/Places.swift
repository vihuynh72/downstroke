import AppKit
import Carbon.HIToolbox

// The apps that somebody dictates into.

private var server: Process?
func serve() {
    guard server == nil else { return }
    let new = Process()
    (new.executableURL, new.arguments) = (URL(filePath: "/usr/bin/env"), ["python3", "live/serve.py"])
    try! new.run(); server = new; wait(1)
}

/// Has a line of JavaScript carried out in a tab, and gives back its value.
func web(_ js: String, tab: Int = 1) -> String {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:8123/do?tab=\(tab)")!)
    (request.httpMethod, request.httpBody, request.timeoutInterval) = ("POST", Data(js.utf8), 10)
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var said = "<no server>"
    URLSession.shared.dataTask(with: request) { data, _, error in
        if let data, let value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) { said = value as? String ?? "\(value)" } else if let error { said = "<\(error.localizedDescription)>" }
        done.signal()
    }.resume()
    done.wait()
    return said
}

func chrome() { browser("Google Chrome", ["--no-first-run", "--no-default-browser-check", "--user-data-dir=/tmp/chrome-live"]) }
func safari() { browser("Safari") }

func browser(_ app: String, _ arguments: [String] = []) {
    serve()
    func open(_ tab: Int) {
        run("/usr/bin/open", ["-a", app] + (arguments.isEmpty ? ["http://127.0.0.1:8123/?tab=\(tab)"] : ["--args"] + arguments + ["http://127.0.0.1:8123/?tab=\(tab)"]))
        if !until(60, { web("document.title", tab: tab) == "Fields \(tab)" }) { note("       the page does not come"); picture("no page") }
    }
    open(1)
    guard web("document.title") == "Fields 1" else { return check("the page comes", false) }
    until(10) { front() == app }; wait(2)
    picture("\(app) at first")
    copy("what I had copied")
    let names = ["t": "a textarea", "i": "one line", "c": "an editable box", "m": "an editor as in chats"]
    for id in ["t", "i", "c", "m"] {
        note("   -- \(names[id]!)")
        note("       begin: \(web("begin('\(id)')"))"); wait(0.5)
        let read = { web("text('\(id)')") }
        dictate("We meet at the station at ten.", read: read); wait(1.2)
        dictate("Bring the tickets and something to drink.", read: read); wait(1.2)
        check("both stand there once, with one space", plain(read()).components(separatedBy: "tickets").count == 2 && read().contains(". Bring"), read().debugDescription)
        note("       pastes: \(web("pastes.length")), keys that the page saw: \(web("keys.length")), Escape: \(web("keys.filter(k => k == 'Escape').length"))")
    }
    checkClipboard("what I had copied")
    picture("\(app), four fields")

    note("   -- in the middle of a sentence")
    _ = web("begin('t', 'We have to buy bread tomorrow.'); $('t').setSelectionRange(20, 20)"); wait(0.3)
    dictate("And some fresh butter.", read: { web("text('t')") })

    note("   -- a password")
    _ = watch.take(); _ = web("begin('p')"); wait(0.5)
    var before = history().count
    talk("This must not go into a password."); until(60) { history().count > before }; until(10) { barWords().contains("clipboard") }; wait(0.5)
    check("nothing is in the password field", web("text('p')") == "", web("text('p').length"))
    checkLeft(history().last, "password", bar: watch.take())
    until(8) { barWords() == "" }

    note("   -- a button")
    _ = watch.take(); _ = web("begin('b')"); wait(0.5); before = history().count
    talk("There is no field here at all."); until(60) { history().count > before }; until(10) { barWords().contains("clipboard") }; wait(0.5)
    checkLeft(history().last, "no text field", bar: watch.take())
    until(8) { barWords() == "" }

    note("   -- Escape goes to the page again afterwards")
    _ = web("begin('t')"); tap(kVK_Escape); wait(0.3)
    check("Escape reaches the page", web("keys.join()") == "Escape", web("keys.join()"))

    note("   -- two tabs")
    open(2); wait(1); _ = web("begin('t', 'second tab ')", tab: 2)
    chord(kVK_ANSI_1); wait(1); _ = web("begin('t')"); wait(0.3)
    check("the first tab is in front", web("document.visibilityState") == "visible")
    _ = watch.take(); before = history().count
    talk("This belongs into the first tab."); wait(0.05); chord(kVK_ANSI_2)
    until(60) { history().count > before }; wait(3)
    note("       first tab: \(web("text('t')").debugDescription), second tab: \(web("text('t')", tab: 2).debugDescription), bar: \(watch.take())")
    check("nothing came into the second tab", web("text('t')", tab: 2) == "second tab ")
    picture("\(app), two tabs")
    until(8) { barWords() == "" }
}

/// A shell at its prompt, and a program that reads lines. Nothing may be sent by itself.
func terminal() {
    func last(_ count: Int = 4) -> String { field().split(separator: "\n").suffix(count).joined(separator: " ⏎ ") }
    run("/usr/bin/open", ["-a", "Terminal"])
    until(30) { front() == "Terminal" && field().count > 5 }; wait(2)
    note("       it shows \(last())")
    copy("what I had copied")
    note("   -- a shell")
    var lines = field().split(separator: "\n").count
    dictate("List all the files in this folder.", read: { field() }); wait(1.2)
    note("       now: \(last(2))")
    dictate("And then count them.", read: { field() }); wait(1.2)
    note("       now: \(last(2))")
    check("nothing was run", field().split(separator: "\n").count <= lines + 1, "\(lines) lines before, \(field().split(separator: "\n").count) now")
    check("word for word: small at the start, no full stop", field().contains("list all the files in this folder and then count them") && !field().contains("them."), last(2))
    checkClipboard("what I had copied")
    picture("a shell")
    chord(kVK_ANSI_U, kVK_Control, controlFlag); wait(0.3)

    note("   -- a text with a line break, once more, in a shell")
    textEdit()
    dictate("First we go home. New line. Then we eat.")
    run("/usr/bin/open", ["-a", "Terminal"]); until(10) { front() == "Terminal" }; wait(1)
    lines = field().split(separator: "\n").count
    control(true); wait(0.05); turn(55, controlFlag | commandFlag); wait(0.08); turn(55, controlFlag); wait(0.03); control(false); wait(2.5)
    note("       now: \(last(4))")
    check("nothing was run", !field().lowercased().contains("not found"), last(4))
    picture("a line break in a shell")
    chord(kVK_ANSI_C, kVK_Control, controlFlag); wait(0.3)

    note("   -- a program that reads lines")
    run("/usr/bin/open", ["-a", "Terminal", "live/reader.command"]); until(20) { field().contains("It reads lines") }; wait(1)
    dictate("Please look at the login page. It is too slow.", read: { field() }); wait(1.2)
    dictate("And write a test for it.", read: { field() }); wait(1.2)
    note("       now: \(last(3))")
    check("nothing was sent", !field().contains("GOT"), last(3))
    control(true); wait(0.05); turn(55, controlFlag | commandFlag); wait(0.08); turn(55, controlFlag); wait(0.03); control(false); wait(2)
    note("       once more: \(last(3))")
    tap(kVK_Return); wait(0.5)
    check("what was sent is one line", field().components(separatedBy: "GOT").count == 2, last(3))
    picture("a program that reads lines")
}
