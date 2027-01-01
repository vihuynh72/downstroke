import AppKit
import ApplicationServices

// What a person sees: what stands in the field, on the clipboard, in the history and in the bar.

let out = URL(filePath: ProcessInfo.processInfo.environment["OUT"] ?? "out")
private let started = ProcessInfo.processInfo.systemUptime
private let lock = NSLock()
private let paper: FileHandle = {
    let url = out.appending(path: "report.txt")
    FileManager.default.createFile(atPath: url.path, contents: nil)
    return try! FileHandle(forWritingTo: url)
}()

func now() -> Double { ProcessInfo.processInfo.systemUptime - started }

func note(_ line: String) {
    lock.withLock {
        let line = String(format: "%7.2f  ", now()) + line
        print(line)
        paper.write(Data((line + "\n").utf8))
    }
}

func title(_ name: String) { note(""); note("== \(name)") }

var failures: [String] = []
func check(_ what: String, _ isSo: Bool, _ more: String = "") {
    if !isSo { failures.append("\(current): \(what)") }
    note("\(isSo ? "ok     " : "WRONG  ")\(what)\(more.isEmpty ? "" : "   \(more)")")
}
/// The case that is being tried.
var current = ""

// MARK: - Accessibility

func ax(_ node: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success ? value : nil
}
func node(_ value: AnyObject?) -> AXUIElement? {
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}
func children(_ node: AXUIElement) -> [AXUIElement] { ax(node, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

/// What has the keyboard.
func focus() -> AXUIElement? {
    if let found = node(ax(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)) { return found }
    guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
    return node(ax(AXUIElementCreateApplication(front.processIdentifier), kAXFocusedUIElementAttribute))
}
/// The text of what has the keyboard.
func field() -> String { focus().flatMap { ax($0, kAXValueAttribute) as? String } ?? "<no text>" }

func caret() -> CFRange? {
    guard let field = focus(), let value = ax(field, kAXSelectedTextRangeAttribute) else { return nil }
    var range = CFRange()
    return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
}

/// Where a stretch of the text stands on the screen.
func place(of location: Int, length: Int = 1) -> CGRect? {
    guard let field = focus() else { return nil }
    var range = CFRange(location: location, length: length), value: CFTypeRef?, rect = CGRect.zero
    guard AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString, AXValueCreate(.cfRange, &range)!, &value) == .success,
          AXValueGetValue(value as! AXValue, .cgRect, &rect) else { return nil }
    return rect
}

func front() -> String { wait(0.05); return NSWorkspace.shared.frontmostApplication?.localizedName ?? "nobody" }

/// All words that an element shows, the nearest first.
func words(in node: AXUIElement, depth: Int = 8) -> [String] {
    var all: [String] = []
    for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] { if let text = ax(node, key) as? String, !text.isEmpty { all.append(text) } }
    guard depth > 0 else { return all }
    return all + children(node).flatMap { words(in: $0, depth: depth - 1) }
}

// MARK: - The app

let theApp = URL(filePath: ProcessInfo.processInfo.environment["APP"] ?? "build/openwhisper.app")
let itsName = "dev.vihuynh72.dictation"
private var process: Process?
private(set) var pid: pid_t = 0
var isAlive: Bool { process.map(\.isRunning) ?? (pid != 0 && kill(pid, 0) == 0) }
/// With OWN=1 macOS opens the app, as it does for a person, and the app needs permissions of its own. Otherwise it is started from
/// here, and has those of the shell.
let isOnItsOwn = ProcessInfo.processInfo.environment["OWN"] == "1"

func startApp() {
    if isOnItsOwn {
        process = nil
        if shell("sudo sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"select count(*) from access where client='\(itsName)' and auth_value=2\"") != "3" { giveRights() }
        run("/usr/bin/open", [theApp.path])
        until(20) { pid = NSRunningApplication.runningApplications(withBundleIdentifier: itsName).first?.processIdentifier ?? 0; return pid != 0 }
        return note("macOS has opened the app as \(pid)")
    }
    let new = Process(), log = out.appending(path: "app.log")
    if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
    let file = try! FileHandle(forWritingTo: log)
    file.seekToEndOfFile()
    (new.executableURL, new.standardOutput, new.standardError) = (theApp.appending(path: "Contents/MacOS/OpenWhisper"), file, file)
    try! new.run()
    (process, pid) = (new, new.processIdentifier)
    note("the app runs as \(pid)")
}

/// What a person allows in System Settings, written into the lists of macOS.
func giveRights() {
    func allow(_ list: String, _ sudo: String, _ service: String) {
        let sql = "create temp table t as select * from access limit 1; update t set service='\(service)', client='\(itsName)', client_type=0, csreq=null, auth_value=2, auth_reason=3, indirect_object_identifier='UNUSED', indirect_object_code_identity=null; insert or replace into access select * from t;"
        let said = shell("\(sudo) sqlite3 \"\(list)\" \"\(sql)\"")
        if !said.isEmpty { note("       \(service): \(said)") }
    }
    for service in ["kTCCServiceAccessibility", "kTCCServicePostEvent", "kTCCServiceListenEvent"] { allow("/Library/Application Support/com.apple.TCC/TCC.db", "sudo", service) }
    allow("$HOME/Library/Application Support/com.apple.TCC/TCC.db", "", "kTCCServiceMicrophone")
    shell("sudo killall tccd; sleep 1")
}

func memory() -> Int { Int(run("/bin/ps", ["-o", "rss=", "-p", "\(pid)"])).map { $0 / 1024 } ?? 0 }

struct Shown { var name = "", rect = CGRect.zero, number = 0 }
/// The windows of the app that are on the screen, above all others.
func windows(of pid: pid_t = pid) -> [Shown] {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowLayer as String] as? Int ?? 0) > 25 }.map {
        Shown(name: $0[kCGWindowName as String] as? String ?? "", rect: CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary)!,
              number: $0[kCGWindowNumber as String] as? Int ?? 0)
    }
}
/// The bar is the one that is 480 wide at the bottom, and the panel the one that is higher.
var bar: Shown? { windows().first { $0.rect.width == 480 && $0.rect.height != 490 } }
var panel: Shown? { windows().first { $0.rect.height == 490 } }

/// What the bar says, in the words that VoiceOver reads.
func barWords() -> String { isAlive ? barWords(of: pid) : "<the app is gone>" }
func barWords(of pid: pid_t) -> String {
    guard let bar = windows(of: pid).first(where: { $0.rect.width == 480 && $0.rect.height != 490 }) else { return "" }
    for window in ax(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
        var size = CGSize.zero
        guard let value = ax(window, kAXSizeAttribute), AXValueGetValue(value as! AXValue, .cgSize, &size), size == bar.rect.size else { continue }
        let said = words(in: window).filter { !$0.isEmpty }
        if !said.isEmpty { return said.joined(separator: " | ") }
    }
    return "<something \(Int(bar.rect.width)) x \(Int(bar.rect.height))>"
}

// MARK: - Pictures

private var count = 0
private(set) var shots: [(name: String, file: URL)] = []
/// A picture of a part of the screen, or of all of it.
func picture(_ name: String, _ rect: CGRect? = nil) {
    let number = lock.withLock { count += 1; return count }
    let clean = name.map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce(into: "") { if !($1 == "-" && $0.last == "-") { $0.append($1) } }
    let file = out.appending(path: String(format: "%03d-%@-%@.png", number, current, String(clean.prefix(60))))
    var arguments = ["-x"]
    if let rect { arguments.append("-R\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))") }
    run("/usr/sbin/screencapture", arguments + [file.path], limit: 10)
    lock.withLock { if rect != nil { shots.append((name, file)) } }
}

/// All small pictures on one sheet, each with its name.
func sheet(_ name: String) {
    let images = lock.withLock { defer { shots = [] }; return shots }.compactMap { shot in NSImage(contentsOf: shot.file).map { (shot.name, $0, shot.file) } }
    guard !images.isEmpty else { return }
    let columns = 2, cell = NSSize(width: 560, height: 110), rows = (images.count + columns - 1) / columns
    let size = NSSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
    for (i, (name, image, _)) in images.enumerated() {
        let x = CGFloat(i % columns) * cell.width, y = size.height - CGFloat(i / columns + 1) * cell.height
        let scale = min(1, (cell.width - 20) / image.size.width, (cell.height - 26) / image.size.height)
        image.draw(in: NSRect(x: x + 10, y: y + 4, width: image.size.width * scale, height: image.size.height * scale))
        ("\(i + 1). " + name.prefix(90) as NSString).draw(at: NSPoint(x: x + 10, y: y + cell.height - 18), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: out.appending(path: "sheet-\(name).png"))
    for (_, _, file) in images { try? FileManager.default.removeItem(at: file) }
}

// MARK: - The bar over time

/// Writes down all that the bar shows and when, with a picture of each.
final class BarWatch: @unchecked Sendable {
    private var said: [(time: Double, words: String)] = []
    private let lock = NSLock()
    var takesPictures = true, isOn = true

    init() {
        let thread = Thread { [self] in
            var last = ""
            while true {
                usleep(40_000)
                guard isOn, pid != 0 else { continue }
                let words = barWords()
                guard words != last else { continue }
                // The download counts up, and one line of it is enough.
                let isCounting = words.hasPrefix("Getting the speech model,") && last.hasPrefix("Getting the speech model,")
                last = words
                lock.withLock { said.append((now(), words)) }
                if !isCounting { note("                 bar: \(words.isEmpty ? "(nothing)" : words)") }
                if takesPictures, !isCounting, let rect = bar?.rect {
                    usleep(120_000)
                    picture(words, rect.insetBy(dx: -20, dy: -6))
                }
            }
        }
        thread.start()
    }

    /// What it has said since the last question.
    func take() -> [String] { lock.withLock { defer { said = [] }; return said.map(\.words).filter { !$0.isEmpty } } }
}

// MARK: - The history and the clipboard

struct Kept: Decodable { var id: UUID, date: Date, seconds: Double, heard: String, text: String, app: String, bundle: String, window: String?, isScribe: Bool }

let home = URL.applicationSupportDirectory.appending(path: "openwhisper")
/// All that the history has on the disk, the oldest first, in its last version.
func history() -> [Kept] {
    let folder = home.appending(path: "texts"), files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.sorted() ?? []
    var order: [UUID] = [], all: [UUID: Kept] = [:]
    for file in files {
        guard let data = try? Data(contentsOf: folder.appending(path: file)) else { continue }
        for line in data.split(separator: 10) {
            guard let one = try? JSONDecoder().decode(Kept.self, from: line) else { note("       a line of the history cannot be read: \(String(decoding: line, as: UTF8.self).prefix(200))"); continue }
            if all[one.id] == nil { order.append(one.id) }
            all[one.id] = one
        }
    }
    return order.compactMap { all[$0] }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
/// Only when nothing is on its way, because reading it counts as a paste.
func clipboard() -> String { NSPasteboard.general.string(forType: .string) ?? "<nothing>" }
