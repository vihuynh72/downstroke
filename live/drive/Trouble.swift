import AppKit
import Carbon.HIToolbox

// Many at once, and what goes wrong in a life: copying meanwhile, quitting, a crash, sound that goes away.

/// The same row of chances every time.
struct Chance: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Short sentences, each with a word that no other one has.
let animals = ["horse", "tiger", "rabbit", "monkey", "elephant", "chicken", "spider", "turtle", "penguin", "lion", "camel", "dolphin", "squirrel", "zebra", "eagle", "donkey", "giraffe",
               "crocodile", "parrot", "butterfly", "kangaroo", "octopus", "panda", "wolf", "snake"]
let things = ["a yellow hat", "two long ropes", "a broken window", "some old books", "a cup of coffee", "three green apples", "a silver spoon", "the wrong shoes"]
func sentence(_ i: Int) -> (text: String, key: String) {
    let animal = animals[i % animals.count], isSecond = i / animals.count % 2 == 1
    return (isSecond ? "My \(animal) is hiding \(things[i % things.count])." : "The \(animal) has \(things[(i * 3) % things.count]).", (isSecond ? "my " : "the ") + animal)
}

/// What became of many sentences: each once, and in their order.
func judge(_ wanted: [Int], unwanted: [Int] = [], in text: String) {
    let text = plain(text)
    var last = text.startIndex, wrong: [String] = []
    for i in wanted {
        let key = sentence(i).key, count = text.components(separatedBy: key).count - 1
        if count != 1 { wrong.append("\(key): \(count) times") } else if let at = text.range(of: key)?.lowerBound { if at < last { wrong.append("\(key) is too early") }; last = at }
    }
    for i in unwanted where text.contains(sentence(i).key) { wrong.append("\(sentence(i).key) should not be there") }
    check("\(wanted.count) sentences stand there once and in order", wrong.isEmpty, wrong.joined(separator: ", "))
}

func settle(_ seconds: Double = 240) { until(seconds) { barWords() == "" }; wait(2); until(seconds) { barWords() == "" } }

/// Fifty in a row, with pauses by chance and all the ways to press the keys.
func many() { many(50, seed: 7) }
func few() { many(12, seed: 3) }
func many(_ count: Int, seed: UInt64) {
    textEdit(); _ = watch.take(); watch.takesPictures = false
    defer { watch.takesPictures = true }
    for i in 0..<count { _ = voice(sentence(i).text) }
    var chance = Chance(state: seed), wanted: [Int] = [], unwanted: [Int] = []
    let before = history().count, memoryBefore = memory(), start = now()
    for i in 0..<count {
        let way = Int.random(in: 0..<10, using: &chance), pause = Double.random(in: 0.1...2.5, using: &chance)
        switch way {
        case 0..<5: talk(sentence(i).text); wanted.append(i)
        case 5..<7: talk(sentence(i).text, .twice, before: Double.random(in: 0.05...0.4, using: &chance)); wanted.append(i)
        case 7:
            // A shortcut right before, and a bumped key in the middle.
            fn(true); wait(0.06); tap(kVK_End, fnFlag | arrowFlag); fn(false); wait(0.15)
            talk(sentence(i).text) { wait($0 * 0.6); tap(kVK_F16, fnFlag); wait($0 * 0.4) }; wanted.append(i)
        case 8:
            begin(.hold); wait(0.3); wait(say(sentence(i).text) * 0.7); tap(kVK_Escape, fnFlag); beQuiet(); fn(false); unwanted.append(i)
        default:
            // Only touched.
            fn(true); wait(0.1); fn(false); wait(0.6)
            talk(sentence(i).text, after: 0.02); wanted.append(i)
        }
        if i % 10 == 9 { note("       \(i + 1) said, \(history().count - before) in the history, \(memory()) MB, bar \(barWords().debugDescription)") }
        wait(pause)
        guard isAlive else { return check("the app still lives", false) }
    }
    settle()
    note(String(format: "       all of it took %.0f s, memory %d MB -> %d MB", now() - start, memoryBefore, memory()))
    judge(wanted, unwanted: unwanted, in: field())
    judge(wanted, in: history().dropFirst(before).map(\.text).joined(separator: " "))
    let said = watch.take(), odd = said.filter { !["Listening", "Writing"].contains($0) && !$0.hasPrefix("Listening") }
    check("the bar says nothing else", odd.isEmpty, odd.joined(separator: " > "))
    note("       written: \(field().debugDescription)")
}

/// Somebody, or a program, copies all the time.
func copying() {
    textEdit(); _ = watch.take()
    for i in 0..<20 { _ = voice(sentence(i).text) }
    note("   -- once in every dictation, at some moment")
    var chance = Chance(state: 11)
    for i in 0..<10 {
        talk(sentence(i).text)
        wait(Double.random(in: 0...2, using: &chance)); copy("copied \(i)")
        until(60) { plain(field()).contains(sentence(i).key) }
        wait(1.5)
        if clipboard() != "copied \(i)" { check("what was copied in \(i) is there", false, clipboard()) }
    }
    judge(Array(0..<10), in: field())
    check("nothing of what was copied stands there", !field().contains("copied"), field().debugDescription)
    note("   -- all the time")
    textEdit()
    let loop = Process()
    (loop.executableURL, loop.arguments) = (URL(filePath: "/bin/bash"), ["-c", "i=0; while true; do i=$((i+1)); echo \"junk $i\" | pbcopy; sleep 0.05; pbpaste > /dev/null; done"])
    try! loop.run()
    for i in 10..<20 { talk(sentence(i).text); wait(0.4) }
    settle(); loop.terminate(); wait(1)
    check("the app lives", isAlive)
    note("       written: \(field().debugDescription)"); note("       the bar said \(watch.take().filter { $0 != "Listening" && $0 != "Writing" })")
    judge(Array(10..<20), in: history().suffix(10).map(\.text).joined(separator: " "))
    copy("x"); dictate("After that it still works.")
}

/// It is quit or killed while somebody talks.
func ends() {
    func begins(_ name: String, _ stop: () -> Void) {
        note("   -- \(name)")
        textEdit()
        let before = history().count
        begin(.hold); wait(0.25); say("This is an important thought, and the app ends in the middle of it, before I am done."); wait(3.5)
        stop(); let gone = until(8) { !isAlive }
        beQuiet(); fn(false); wait(0.5)
        check("it has ended", gone); note("       muted \(String(describing: isMuted()))")
        if isAlive { kill(pid, SIGKILL); wait(1) }
        startApp(); wait(6); until(60) { barWords() == "" }
        let new = history().dropFirst(before)
        note("       in the history: \(new.map(\.text)), files: \(shell("find ~/Library/Application\\ Support/openwhisper -newermt '-40 seconds' -type f | grep -v models | sed 's/.*openwhisper.//'").split(separator: "\n").joined(separator: ", "))")
        check("what was said is not lost", !new.isEmpty || !shell("find ~/Library/Application\\ Support/openwhisper -newermt '-40 seconds' -type f -path '*sound*'").isEmpty)
        dictate("And now it works again.")
    }
    begins("kill -9") { kill(pid, SIGKILL) }
    begins("kill") { kill(pid, SIGTERM) }
    begins("quit as from the Dock") { NSRunningApplication(processIdentifier: pid)?.terminate() }
    note("   -- quit while a text is on its way")
    textEdit(); let before = history().count
    talk("This one was said to its end, and then the app is quit."); wait(0.05); NSRunningApplication(processIdentifier: pid)?.terminate(); until(20) { !isAlive }
    startApp(); wait(6)
    note("       in the history: \(history().dropFirst(before).map(\.text)), in the field: \(field().debugDescription)")
    check("it is not lost", history().count > before)
}

/// Other sound is muted while somebody talks, and comes back.
func mute() {
    shell("defaults write dev.vihuynh72.dictation mutesOtherSound -bool true"); wait(0.5)
    defer { shell("defaults write dev.vihuynh72.dictation mutesOtherSound -bool false"); wait(0.5) }
    textEdit()
    check("not muted before", isMuted() == false)
    fn(true); wait(0.15); let early = isMuted(); wait(0.6); let during = isMuted(); wait(1); fn(false)
    check("muted while the key is held, and not in the first moment", during == true && early == false, "\(String(describing: early)) \(String(describing: during))")
    check("and not after", until(30) { isMuted() == false })
    for _ in 0..<5 { fn(true); wait(0.06); tap(kVK_End, fnFlag | arrowFlag); fn(false); wait(0.3); if isMuted() == true { check("a shortcut mutes nothing", false) } }
    fn(true); wait(1); tap(kVK_Escape, fnFlag); fn(false); check("and not after Escape", until(5) { isMuted() == false })
    fn(true); wait(1); kill(pid, SIGKILL); wait(0.5); fn(false)
    note("       after a crash it is muted: \(String(describing: isMuted()))")
    startApp(); check("the next start brings the sound back", until(20) { isMuted() == false }); wait(5)
}

/// The sound system of macOS starts anew while somebody talks.
func sound() {
    textEdit(); _ = watch.take()
    let before = history().count
    begin(.hold); wait(0.25); wait(say("The first half of this is heard, and then the sound goes away for a moment.")); wait(0.2)
    shell("sudo killall coreaudiod"); wait(4)
    note("       the bar: \(barWords())"); picture("the sound has gone", bar?.rect.insetBy(dx: -20, dy: -6))
    fn(false); until(60) { history().count > before }; wait(3)
    note("       written \(field().debugDescription), history \(history().dropFirst(before).map(\.text)), bar \(watch.take())")
    check("the first half is not lost", history().dropFirst(before).contains { $0.text.contains("first half") })
    shell("SwitchAudioSource -s 'BlackHole 2ch' -t input; SwitchAudioSource -s 'BlackHole 2ch' -t output; osascript -e 'set volume output volume 100'"); wait(2)
    settle(); dictate("After that it hears me again.")
}

/// As somebody starts it who has just installed it: macOS has allowed nothing yet.
func allow() {
    if isAlive { kill(pid, SIGKILL); wait(1) }
    let id = "dev.vihuynh72.dictation", list = "/Library/Application Support/com.apple.TCC/TCC.db"
    shell("sudo tccutil reset All \(id)"); textEdit()
    run("/usr/bin/open", [theApp.path]); wait(4)
    func itsPid() -> pid_t { NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier ?? 0 }
    func line() -> String { windows(of: itsPid()).filter { $0.rect.width == 480 }.isEmpty ? "" : (ax(AXUIElementCreateApplication(itsPid()), kAXWindowsAttribute) as? [AXUIElement] ?? []).flatMap { words(in: $0) }.joined(separator: " | ") }
    note("       it runs as \(itsPid()), and the bar says \(line().debugDescription)"); picture("nothing is allowed yet")
    check("the bar asks", line().contains("Click to let openwhisper write for you"))
    guard let bar = windows(of: itsPid()).first(where: { $0.rect.width == 480 })?.rect else { return }
    picture("the question", bar.insetBy(dx: -20, dy: -6))
    click(CGPoint(x: bar.midX, y: bar.midY)); wait(8)
    note("       after the click: \(line().debugDescription), in front \(front())"); picture("after the click")
    note("       in the list: \(shell("sudo sqlite3 '\(list)' \"select service, client, auth_value from access where client like '%dictation%'\""))")
    shell("sudo sqlite3 '\(list)' \"create temp table t as select * from access where service='kTCCServiceAccessibility' limit 1; update t set client='\(id)', client_type=0, csreq=null, auth_value=2; insert or replace into access select * from t;\"; sudo killall tccd; sleep 1; notifyutil -p com.apple.tcc.access.changed")
    for _ in 0..<12 { wait(1); note("       \(line())") }
    picture("after it was allowed")
    // The question about the microphone.
    let question = ["UserNotificationCenter", "universalAccessAuthWarn", "CoreServicesUIAgent"].flatMap { name in NSWorkspace.shared.runningApplications.filter { $0.localizedName == name || $0.executableURL?.lastPathComponent == name } }
    for app in question { for window in ax(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
        note("       \(app.localizedName ?? "") asks: \(words(in: window))")
        func press(_ node: AXUIElement) -> Bool {
            if ax(node, kAXRoleAttribute) as? String == kAXButtonRole, let name = ax(node, kAXTitleAttribute) as? String, ["Allow", "OK"].contains(name) { note("       pressing \(name)"); return AXUIElementPerformAction(node, kAXPressAction as CFString) == .success }
            return children(node).contains(where: press)
        }
        _ = press(window)
    } }
    for _ in 0..<12 { wait(1); note("       \(line())") }
    picture("after the microphone")
    textEdit(); wait(1)
    let before = history().count
    talk("This is the first thing that I say after the installation."); until(120) { history().count > before }; wait(3)
    note("       written: \(field().debugDescription), history \(history().dropFirst(before).map(\.text)), the bar \(line())"); picture("the first text after the installation")
    check("the first text stands there", plain(field()).contains("after the installation"))
    NSRunningApplication(processIdentifier: itsPid())?.forceTerminate(); wait(1)
}

/// VS Code: a file, and the terminal inside.
func code() {
    let file = out.appending(path: "code.txt"); try? "".write(to: file, atomically: true, encoding: .utf8)
    shell("mkdir -p /tmp/code/User && echo '{\"security.workspace.trust.enabled\": false, \"workbench.startupEditor\": \"none\", \"telemetry.telemetryLevel\": \"off\", \"update.mode\": \"none\", \"files.autoSave\": \"off\"}' > /tmp/code/User/settings.json")
    run("/usr/bin/open", ["-a", "Visual Studio Code", "--args", "--user-data-dir", "/tmp/code", "--disable-extensions", file.path])
    until(60) { front() == "Code" || front() == "Visual Studio Code" }; wait(8)
    note("       in front \(front())"); picture("VS Code")
    copy("what I had copied")
    func saved() -> String { chord(kVK_ANSI_S); wait(0.4); return (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    if let window = NSScreen.main?.frame { click(CGPoint(x: window.midX + 100, y: window.midY - 60)) }
    for text in ["We meet at the station at ten.", "Bring the tickets and something to drink."] {
        let before = history().count; talk(text); until(60) { history().count > before }; wait(2.5)
    }
    note("       in the file: \(saved().debugDescription)"); check("both are in the file", saved().contains("tickets") && saved().contains("station")); picture("VS Code with two sentences")
    note("   -- its terminal")
    chord(kVK_ANSI_Grave, kVK_Control, controlFlag); wait(5); write("cat > /tmp/from-code.txt\n"); wait(1); picture("the terminal in VS Code")
    for text in ["Please look at the login page.", "And write a test for it."] { let before = history().count; talk(text); until(60) { history().count > before }; wait(2.5) }
    check("nothing was sent by itself", ((try? String(contentsOfFile: "/tmp/from-code.txt", encoding: .utf8)) ?? "").isEmpty)
    tap(kVK_Return); wait(0.3); chord(kVK_ANSI_D, kVK_Control, controlFlag); wait(0.5)
    note("       in the terminal: \(((try? String(contentsOfFile: "/tmp/from-code.txt", encoding: .utf8)) ?? "nothing").debugDescription)"); picture("the terminal in VS Code with two sentences")
    note("       kinds: \(history().suffix(4).map { "\($0.app) \($0.window)" })")
}

/// The bar above an app that fills the screen.
func full() {
    textEdit(); chord(kVK_ANSI_F, kVK_Control, controlFlag | commandFlag); wait(0.3)
    turn(59, controlFlag); turn(55, controlFlag | commandFlag); tap(kVK_ANSI_F, controlFlag | commandFlag); turn(55, controlFlag); turn(59, 0); wait(3)
    begin(.hold); wait(0.25); wait(say("This is written in a window that fills the screen.")); picture("a full screen"); fn(false)
    until(60) { field() != "" }; wait(1); note("       written: \(field().debugDescription)")
    turn(59, controlFlag); turn(55, controlFlag | commandFlag); tap(kVK_ANSI_F, controlFlag | commandFlag); turn(55, controlFlag); turn(59, 0); wait(2)
}
