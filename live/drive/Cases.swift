import AppKit
import AVFoundation
import Carbon.HIToolbox

let cases: [String: () -> Void] = [
    "facts": facts, "first": first, "start": start, "second": second, "middle": middle, "free": free, "escape": escape, "terminal": terminal, "chrome": chrome, "safari": safari,
    "long": long, "elsewhere": elsewhere, "again": again, "panel": panelCase, "scribe": scribe, "many": many, "few": few,
    "copying": copying, "ends": ends, "mute": mute, "sound": sound, "allow": allow, "code": code, "full": full,
    "edge": edge, "firefox": firefox, "small": small, "manager": manager, "habits": habits, "willow": willow,
    "fieldsInChrome": fieldsInChrome, "fieldsInSafari": fieldsInSafari, "tabs": tabs, "slips": slips, "quarter": quarter, "replacing": replacing, "names": names,
]

// MARK: - What everything needs

private var notes = 0
/// A new text in TextEdit, which has the keyboard then.
func textEdit(_ text: String = "") {
    notes += 1
    let file = out.appending(path: "note-\(notes).txt")
    try? text.write(to: file, atomically: true, encoding: .utf8)
    run("/usr/bin/open", ["-a", "TextEdit", file.path])
    if !until(30, { front() == "TextEdit" && field() == text }) { note("       TextEdit is not ready: \(front()) has \(field().prefix(80))"); picture("TextEdit is not ready") }
    wait(0.3)
}

/// Says something, waits for what comes of it, and writes all of it down. `read` is what stands in the field.
@discardableResult
func dictate(_ text: String, _ press: Press = .hold, limit: Double = 90, press meanwhile: (Double) -> Void = { wait($0) }, read: () -> String = field) -> Kept? {
    let old = read(), before = Set(history().map(\.id)), change = NSPasteboard.general.changeCount
    wait(0.1)
    talk(text, press, meanwhile)
    let up = now()
    let hasCome = until(limit) { read() != old }
    let after = now() - up
    until(5) { history().contains { !before.contains($0.id) } }
    let kept = history().last { !before.contains($0.id) }
    note("       said:    \(text)")
    note("       heard:   \(kept?.heard ?? "<not in the history>")")
    note("       written: \(read().debugDescription)   \(hasCome ? String(format: "%.2f s after the key", after) + (NSPasteboard.general.changeCount == change ? ", typed" : ", pasted") : "NOTHING CAME")")
    if let kept { note("       history: \(String(format: "%.1f s", kept.seconds)), \(kept.app), \(kept.window ?? "no title")\(kept.isScribe ? ", Scribe" : "")\(kept.text == kept.heard ? "" : ", text \(kept.text.debugDescription)")") }
    return kept
}

/// What somebody had copied has to be there again, a good second after the paste.
func checkClipboard(_ theirs: String) {
    until(3) { NSPasteboard.general.types?.contains(.init("org.nspasteboard.TransientType")) != true }
    wait(0.2)
    let now = clipboard()
    check("the clipboard is as it was", now == theirs, now == theirs ? "" : now.debugDescription)
}

/// The same words, whatever the signs and capitals are.
func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.split(separator: " ").joined(separator: " ") }

// MARK: - The cases

func facts() {
    let mic = AVCaptureDevice.authorizationStatus(for: .audio)
    note("trusted \(AXIsProcessTrusted()), may post \(CGPreflightPostEventAccess()), may listen \(CGPreflightListenEventAccess()), may take pictures \(CGPreflightScreenCaptureAccess())")
    note("microphone \(mic.rawValue) (3 is allowed), clipboard \(NSPasteboard.general.accessBehavior.rawValue) (0 default, 1 ask, 2 always, 3 never)")
    note("screens \(NSScreen.screens.map { "\($0.frame) \($0.visibleFrame) x\($0.backingScaleFactor)" })")
    note("in front \(front()), muted \(String(describing: isMuted())), Fn does \(shell("defaults read com.apple.HIToolbox AppleFnUsageType"))")
    note("keyboard \(shell("defaults read com.apple.HIToolbox AppleSelectedInputSources | tr -d '\\n'"))")
    let list = "'/Library/Application Support/com.apple.TCC/TCC.db'"
    note("lists \(shell("sudo ls -la ~/Library/Application\\ Support/com.apple.TCC; sudo sqlite3 \(list) \"select service || ' ' || client || ' ' || client_type || ' ' || auth_value from access where service like '%Micro%' or service like '%Paste%' or service like '%PostEvent%'\"").replacing("\n", with: " ; "))")
    picture("the whole screen")
}

/// The first start. Without the model on the disk it is downloaded.
func first() {
    let hasModel = FileManager.default.fileExists(atPath: home.appending(path: "models").path)
    note("       the model is \(hasModel ? "there already" : "not there yet")")
    textEdit()
    copy("what I had copied")
    startApp()
    if !hasModel { check("the bar shows the download", until(30) { barWords().contains("Getting the speech model") }) }
    until(600) { barWords() == "" }
    wait(3)
    picture("after the start")
    dictate("This is the first sentence that I dictate on this Mac.", limit: 300)
    checkClipboard("what I had copied")
    picture("the first sentence")
}

/// Only starts it, for the cases behind this one.
func start() {
    for text in ["This is something that I do not want to write after all.", "No.", "These are free hands.", "The blue one is still on the lake.", "Nobody has closed it.", "Nine ships are in the bay.",
                 "This is an important thought, and the app ends in the middle of it, before I am done.", "The first half of this is heard, and then the sound goes away for a moment.",
                 "This is written in a window that fills the screen.", "A click ends this one.", "The cat sleeps on the chair all day.", "Somebody is called away now."] { _ = voice(text) }
    startApp()
    until(300) { barWords() == "" }
    wait(3)
}

func second() {
    textEdit()
    copy("what I had copied")
    dictate("The first thing is to open the door.")
    dictate("Then we can go outside and look at the garden.")
    checkClipboard("what I had copied")
    picture("two sentences")
}
