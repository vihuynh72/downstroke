import AppKit
import Carbon.HIToolbox

// The first start of somebody who has just installed it: macOS has allowed nothing yet, and everything is done by hand.

private func copies() -> [pid_t] { NSRunningApplication.runningApplications(withBundleIdentifier: itsName).map(\.processIdentifier).sorted() }
private let list = "/Library/Application Support/com.apple.TCC/TCC.db"
private func rows() -> String {
    let ask = "\"select service || '=' || auth_value from access where client='\(itsName)'\""
    return (shell("sudo sqlite3 '\(list)' \(ask)") + "\n" + shell("sqlite3 \"$HOME/Library/Application Support/com.apple.TCC/TCC.db\" \(ask)"))
        .split(separator: "\n").joined(separator: " ").replacing("kTCCService", with: "")
}

private var last = ""
/// Writes down every change of what the bar says, which copies of the app run, and who is in front.
private func follow(_ seconds: Double, until isDone: (String) -> Bool = { _ in false }) -> Bool {
    let end = now() + seconds
    while now() < end {
        let pids = copies(), line = pids.map { barWords(of: $0) }.joined(separator: " + "), state = "bar \(line.debugDescription), runs as \(pids), in front \(front())"
        if state != last { note("       \(state)"); last = state }
        if isDone(line) { return true }
        wait(0.1)
    }
    return false
}

private func all(_ role: String, in node: AXUIElement, depth: Int = 16) -> [AXUIElement] {
    (ax(node, kAXRoleAttribute) as? String == role || ax(node, kAXSubroleAttribute) as? String == role ? [node] : []) + (depth > 0 ? children(node).flatMap { all(role, in: $0, depth: depth - 1) } : [])
}
private func frame(_ node: AXUIElement) -> CGRect {
    var point = CGPoint.zero, size = CGSize.zero
    if let value = ax(node, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &point) }
    if let value = ax(node, kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
    return CGRect(origin: point, size: size)
}
private func app(_ name: String) -> AXUIElement? {
    NSWorkspace.shared.runningApplications.first { $0.localizedName == name || $0.executableURL?.lastPathComponent == name }.map { AXUIElementCreateApplication($0.processIdentifier) }
}
private func middle(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

/// Questions of macOS that stand on the screen, with what they say.
private func questions() -> [(app: String, window: AXUIElement)] {
    ["UserNotificationCenter", "universalAccessAuthWarn", "CoreServicesUIAgent", "SecurityAgent", "coreautha", "LocalAuthenticationRemoteService", "tccd", "Problem Reporter"].flatMap { name in
        (app(name).flatMap { ax($0, kAXWindowsAttribute) as? [AXUIElement] } ?? []).map { (name, $0) }
    }
}

/// macOS asks about the microphone once, and somebody presses Allow.
func allowMicrophone(within seconds: Double) {
    guard until(seconds, { !questions().isEmpty }) else { return }
    wait(0.5)
    for question in questions() {
        note("       \(question.app) asks: \(words(in: question.window))")
        if let button = all(kAXButtonRole, in: question.window).first(where: { ["Allow", "OK"].contains(ax($0, kAXTitleAttribute) as? String ?? "") }) { click(middle(frame(button))) }
    }
}

func allow() {
    let account = shell("stat -f %Su /dev/console"), password = "Live-2027-key"
    note("       the account \(account): \(shell("sudo dscl . -passwd /Users/\(account) \(password); dscl . -authonly \(account) \(password) && echo the password is right; dscl . -read /Users/\(account) RealName").replacing("\n", with: " "))")
    shell("sudo tccutil reset All \(itsName)")
    textEdit(); wait(1)
    note("       allowed so far: \(rows().debugDescription)")
    run("/usr/bin/open", [theApp.path])
    _ = follow(6) { $0.contains("Click") }; _ = follow(1)
    picture("nothing is allowed yet")
    guard let first = copies().first, let bar = windows(of: first).first(where: { $0.rect.width == 480 })?.rect else { return check("the bar is there", false) }
    picture("the question", bar.insetBy(dx: -20, dy: -6))
    check("the bar asks", last.contains("Click to let \(theName) write for you"))
    note("       its windows: \(windows(of: first).map { "\($0.rect)" })")

    note("   -- a click on the bar")
    let clicked = now()
    click(middle(bar))
    let hasChanged = follow(6) { !$0.contains("Click to let") && !$0.isEmpty }
    check("the first click arrives, and the bar says what to do", hasChanged, String(format: "after %.1f s", now() - clicked))
    _ = follow(6); picture("after the click")
    if let bar = windows(of: copies().first ?? 0).first(where: { $0.rect.width == 480 })?.rect { picture("what to do", bar.insetBy(dx: -20, dy: -6)) }
    note("       in the lists now: \(rows().debugDescription)")
    for question in questions() { note("       \(question.app) asks: \(words(in: question.window))") }

    note("   -- the switch in System Settings")
    var isGiven = false
    if let settings = app("System Settings"), until(10, { !all(kAXSwitchSubrole, in: settings).isEmpty }) {
        let switches = all(kAXSwitchSubrole, in: settings)
        for one in switches { note("       switch \(words(in: one)) at \(frame(one)), value \(String(describing: ax(one, kAXValueAttribute)))") }
        // The name stands in the same row.
        let names = all(kAXStaticTextRole, in: settings).filter { (ax($0, kAXValueAttribute) as? String)?.lowercased().contains(theName.lowercased()) == true }
        for name in names { note("       its name at \(frame(name))") }
        if let name = names.first, let one = switches.min(by: { abs(frame($0).midY - frame(name).midY) < abs(frame($1).midY - frame(name).midY) }) ?? switches.first(where: { words(in: $0).joined().lowercased().contains(theName.lowercased()) }) {
            click(middle(frame(one))); _ = follow(3); picture("after the switch")
            for question in questions() { note("       \(question.app) asks: \(words(in: question.window))") }
            write(password); wait(0.3); picture("with the password"); tap(kVK_Return)
            let given = now()
            isGiven = follow(20) { $0.contains("can write for you now") }
            check("it notices by itself that it is allowed", isGiven, String(format: "%.1f s after the password", now() - given)); picture("after the password")
            note("       in the lists now: \(rows().debugDescription)")
        }
    } else { note("       System Settings shows no switch: \(app("System Settings").map { words(in: $0, depth: 12).prefix(40).joined(separator: " | ") } ?? "it does not run")") }

    for services in isGiven ? [] : [["Accessibility"], ["Accessibility", "PostEvent", "ListenEvent"]] {
        note("   -- written into the list: \(services.joined(separator: ", "))")
        let before = copies()
        for service in services {
            let sql = "create temp table t as select * from access where service='kTCCServiceAccessibility' and client_type=1 limit 1; update t set service='kTCCService\(service)', client='\(itsName)', client_type=0, csreq=null, auth_value=2; insert or replace into access select * from t;"
            let said = shell("sudo sqlite3 '\(list)' \"\(sql)\""); if !said.isEmpty { note("       \(said)") }
        }
        shell("sudo killall tccd; sleep 0.5; notifyutil -p com.apple.tcc.access.changed")
        let given = now(); note("       in the lists now: \(rows().debugDescription)")
        isGiven = follow(20) { $0.contains("can write for you now") }
        check("it notices that it is allowed", isGiven, String(format: "%.1f s after it was given, was %@ and is %@", now() - given, "\(before)", "\(copies())")); picture("after it was given")
        if isGiven { break }
    }

    note("   -- the question about the microphone")
    _ = follow(6) { _ in !questions().isEmpty }; wait(1); picture("the microphone")
    allowMicrophone(within: 1)
    _ = follow(25) { $0.contains("see your texts") }; picture("ready")
    note("       in the lists now: \(rows().debugDescription)")

    note("   -- and the first sentence")
    textEdit(); let before = history().count
    talk("This is the first thing that I say after the installation."); _ = follow(60) { _ in field() != "" }; wait(2)
    note("       written: \(field().debugDescription), history \(history().dropFirst(before).map(\.text))"); picture("the first text")
    check("the first text stands there", plain(field()).contains("after the installation"))
    _ = follow(12)
    for pid in copies() { kill(pid, SIGKILL) }
}
