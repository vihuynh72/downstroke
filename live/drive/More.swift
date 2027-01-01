import AppKit
import Carbon.HIToolbox

// More places that people dictate into, and habits that they have.

func edge() { browser("Microsoft Edge", ["--no-first-run", "--no-default-browser-check", "--user-data-dir=/tmp/edge-live"]) }
func firefox() { browser("Firefox", ["-no-remote", "-profile", { shell("mkdir -p /tmp/firefox-live; echo 'user_pref(\"browser.aboutwelcome.enabled\", false); user_pref(\"datareporting.policy.dataSubmissionEnabled\", false); user_pref(\"browser.shell.checkDefaultBrowser\", false); user_pref(\"browser.startup.homepage_override.mstone\", \"ignore\");' > /tmp/firefox-live/user.js"); return "/tmp/firefox-live" }()]) }

/// Small fields: a search that lies over everything, the address of a browser, the search of the Finder, a name.
func small() {
    copy("what I had copied")
    note("   -- Spotlight")
    textEdit("here I write ")
    chord(kVK_Space); wait(1.5)
    note("       the keyboard is in \(focus().map { "\(ax($0, kAXRoleAttribute) as? String ?? "?") \(words(in: $0, depth: 0))" } ?? "nothing")"); picture("Spotlight")
    dictate("Calculator.", limit: 15); wait(0.5); picture("Spotlight with a word"); tap(kVK_Escape); tap(kVK_Escape); wait(0.5)
    check("TextEdit has nothing of it", field() == "here I write ", field())
    note("   -- the search of the Finder")
    run("/usr/bin/open", ["-a", "Finder", "/Applications"]); until(10) { front() == "Finder" }; wait(1); chord(kVK_ANSI_F); wait(1)
    dictate("Calculator.", limit: 15); picture("the search of the Finder"); tap(kVK_Escape); wait(0.3)
    note("   -- the Finder, with no field")
    run("/usr/bin/open", ["-a", "Finder", "/Library"]); wait(1.5); _ = watch.take(); var before = history().count
    talk("There is no field here at all."); until(60) { history().count > before }; wait(1.5); note("       the bar: \(watch.take())"); picture("the Finder")
    check("the text is on the clipboard", clipboard() == history().last?.text, clipboard()); until(8) { barWords() == "" }
    note("   -- the address of Safari")
    run("/usr/bin/open", ["-a", "Safari", "about:blank"]); until(20) { front() == "Safari" }; wait(2); chord(kVK_ANSI_L); wait(0.5)
    dictate("Weather in Lisbon.", limit: 15); picture("the address of Safari")
    note("   -- Notes")
    run("/usr/bin/open", ["-a", "Notes"]); until(20) { front() == "Notes" }; wait(4); picture("Notes at first")
    chord(kVK_ANSI_N); wait(1.5)
    dictate("We need a new lamp for the kitchen.", limit: 20); wait(1); dictate("And a chair.", limit: 20); picture("Notes")
    before = history().count
}

/// The same once more, while a program reads everything that lands on the clipboard, as a clipboard manager does.
func manager() {
    textEdit(); copy("what I had copied")
    let file = out.appending(path: "manager.txt"), loop = Process()
    try? "import AppKit\nvar last = -1, seen: [String] = []\nwhile true {\n  let board = NSPasteboard.general\n  if board.changeCount != last { last = board.changeCount; for item in board.pasteboardItems ?? [] { for type in item.types { _ = item.data(forType: type) } }; print(last, board.string(forType: .string) ?? \"-\") ; fflush(stdout) }\n  usleep(20_000)\n}\n"
        .write(to: out.appending(path: "manager.swift"), atomically: true, encoding: .utf8)
    shell("swiftc '\(out.path)/manager.swift' -o /tmp/manager"); FileManager.default.createFile(atPath: file.path, contents: nil)
    (loop.executableURL, loop.standardOutput) = (URL(filePath: "/tmp/manager"), try! FileHandle(forWritingTo: file)); try! loop.run(); wait(0.5)
    for i in 0..<5 { dictate(sentence(i).text); wait(1.5) }
    judge(Array(0..<5), in: field()); checkClipboard("what I had copied"); loop.terminate()
    note("       it has read \((try? String(contentsOf: file, encoding: .utf8))?.replacing("\n", with: " ; ") ?? "")")
}

/// What people do with the keys besides: a slip, holding it without a word, a pause before the first word, letting go in the middle of a word.
func habits() {
    textEdit(); _ = watch.take(); let before = history().count
    note("   -- held for two seconds without a word"); fn(true); wait(2.2); fn(false); wait(4)
    check("nothing is written", field() == "", field()); note("       in the history: \(history().dropFirst(before).map(\.text)), bar \(watch.take())")
    note("   -- a long pause before the first word"); dictate("[[slnc 3500]] It begins late.")
    note("   -- let go on the last sound"); talk("Water the plants in the garden.", after: 0); until(60) { field().contains("arden") }; wait(1); note("       written: \(field().debugDescription)")
    note("   -- the key goes down together with the first word"); let old = field()
    _ = voice("Nine ships are in the bay."); fn(true); wait(0.02); wait(say("Nine ships are in the bay.") + 0.1); fn(false); until(30) { field() != old }; wait(1); note("       written: \(field().debugDescription)")
    note("   -- one word"); dictate("Yes."); wait(1)
    note("   -- again before the last one is written"); let many = history().count
    for i in 0..<4 { talk(sentence(i).text, after: 0.02); wait(0.05) }
    settle(); note("       written: \(field().debugDescription)"); judge(Array(0..<4), in: field()); check("all four are in the history", history().count == many + 4)
    note("   -- somebody goes on writing by hand while it is heard")
    textEdit(); talk("The first part is spoken.") { wait($0 * 0.4); write("x"); wait($0 * 0.6) }; until(30) { field().count > 3 }; wait(1); note("       written: \(field().debugDescription)")
    note("   -- new lines by voice"); textEdit(); dictate("Dear Nina. New paragraph. The boat is ready. New line. See you soon."); wait(0.5)
    note("   -- a correction"); textEdit(); dictate("Let us meet at three, no, at four."); dictate("We could take the train. Um, the the bus is cheaper.")
}

/// Another dictation app on the same key. This one only has its name and does nothing.
func willow() {
    let id = "com.seewillow.WillowMac", app = "/tmp/Willow Voice.app"
    shell("mkdir -p '\(app)/Contents/MacOS'; echo 'import AppKit; NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()' > /tmp/willow.swift; swiftc /tmp/willow.swift -o '\(app)/Contents/MacOS/willow'")
    try? "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>CFBundleExecutable</key><string>willow</string><key>CFBundleIdentifier</key><string>\(id)</string><key>CFBundleName</key><string>Willow Voice</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>"
        .write(toFile: app + "/Contents/Info.plist", atomically: true, encoding: .utf8)
    shell("codesign -s - '\(app)'; defaults delete \(itsName) closesWillow")
    func runs() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
    textEdit(); run("/usr/bin/open", [app]); check("the other app runs", until(10) { runs() })
    check("the bar offers to close it", until(8) { barWords().contains("Willow Voice uses fn too") }, barWords()); wait(0.5)
    picture("the offer", bar?.rect.insetBy(dx: -20, dy: -6))
    dictate("Talking works while the question is there."); wait(1); note("       the bar says \(barWords().debugDescription)")
    until(5) { barWords().contains("Willow") }
    if let rect = bar?.rect { click(CGPoint(x: rect.midX, y: rect.midY)) }
    check("a click closes it", until(8) { !runs() }); wait(2); check("and the question is gone", barWords() == "", barWords())
    run("/usr/bin/open", [app]); wait(1); check("opened again, it is closed without a question", until(10) { !runs() }, barWords())
    picture("afterwards"); note("       at login: \(shell("sfltool dumpbtm 2>/dev/null | grep -i -A3 openwhisper | head -8").replacing("\n", with: " ; "))")
}
