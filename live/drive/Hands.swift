import AppKit
import AVFoundation
import Carbon.HIToolbox
import CoreAudio

// What a person does: press keys, click, talk, copy. Only for a machine of its own, because all of it is real.

/// Lets time pass, and macOS tell this program what has changed.
func wait(_ seconds: Double) {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        CFRunLoopRunInMode(.defaultMode, 0.005, false)
        usleep(useconds_t(max(0, min(0.01, end - ProcessInfo.processInfo.systemUptime)) * 1_000_000))
    } while ProcessInfo.processInfo.systemUptime < end
}

/// Waits until something is so, and tells whether it has come to that.
@discardableResult
func until(_ seconds: Double, _ isSo: () -> Bool) -> Bool {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    while ProcessInfo.processInfo.systemUptime < end { if isSo() { return true }; wait(0.02) }
    return isSo()
}

let source = CGEventSource(stateID: .hidSystemState)
let fnFlag: UInt64 = 0x80_0000, controlFlag: UInt64 = 0x4_0001, commandFlag: UInt64 = 0x10_0008, shiftFlag: UInt64 = 0x2_0002, arrowFlag: UInt64 = 0x20_0000

/// A modifier goes down or comes up. `flags` are all that are down from then on.
func turn(_ key: Int, _ flags: UInt64) {
    let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: true)!
    event.type = .flagsChanged
    event.flags = CGEventFlags(rawValue: flags | 0x100)
    event.post(tap: .cghidEventTap)
}

func tap(_ key: Int, _ flags: UInt64 = 0) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)!
        event.flags = CGEventFlags(rawValue: flags | 0x100)
        event.post(tap: .cghidEventTap)
        wait(0.03)
    }
}

/// A shortcut with its modifier, as fingers do it.
func chord(_ key: Int, _ modifier: Int = kVK_Command, _ flag: UInt64 = commandFlag) {
    turn(modifier, flag); wait(0.03)
    tap(key, flag)
    turn(modifier, 0); wait(0.03)
}

func fn(_ isDown: Bool, with other: UInt64 = 0) { turn(63, (isDown ? fnFlag : 0) | other) }
func control(_ isDown: Bool, with other: UInt64 = 0) { turn(59, (isDown ? controlFlag : 0) | other) }

/// Writes letters as a person does, one after the other.
func write(_ text: String) {
    for letter in text {
        if letter == "\n" { tap(kVK_Return); continue }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: letter == " " ? 49 : 0, keyDown: down)!
            event.flags = CGEventFlags(rawValue: 0x100)
            var units = Array(String(letter).utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
            event.post(tap: .cghidEventTap)
            wait(0.01)
        }
    }
}

func click(_ place: CGPoint, times: Int = 1) {
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)!.post(tap: .cghidEventTap)
    wait(0.05)
    for count in 1...times {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: place, mouseButton: .left)!
            event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event.post(tap: .cghidEventTap)
            wait(0.03)
        }
    }
    wait(0.1)
}

// MARK: - The voice

private var voices: [String: URL] = [:]
/// The words as sound, made once.
func voice(_ text: String, rate: Int = 185) -> URL {
    if let url = voices[text] { return url }
    let url = out.appending(path: "voice-\(voices.count).aiff")
    run("/usr/bin/say", ["-v", "Samantha", "-r", "\(rate)", "-o", url.path, text])
    voices[text] = url
    return url
}

private var playing: AVAudioPlayer?
/// Says it into the microphone, and returns how long that takes. Make the voice before a key goes down, because that takes a second.
@discardableResult
func say(_ text: String) -> Double {
    let player = try! AVAudioPlayer(contentsOf: voice(text))
    player.prepareToPlay()
    player.play()
    playing = player
    return player.duration
}
func beQuiet() { playing?.stop() }

enum Press { case hold, twice, scribe, scribeTwice }

/// Holds the key, says it and lets go. `meanwhile` comes while the voice is still heard.
func talk(_ text: String, _ press: Press = .hold, before: Double = 0.25, after: Double = 0.15, _ meanwhile: (Double) -> Void = { wait($0) }) {
    _ = voice(text)
    begin(press)
    wait(before)
    meanwhile(say(text))
    wait(after)
    end(press)
}

func begin(_ press: Press) {
    switch press {
    case .hold: fn(true)
    case .twice: fn(true); wait(0.09); fn(false); wait(0.1); fn(true); wait(0.09); fn(false)
    case .scribe: fn(true); wait(0.04); control(true, with: fnFlag)
    case .scribeTwice: for _ in 0..<2 { fn(true); wait(0.03); control(true, with: fnFlag); wait(0.08); control(false, with: fnFlag); wait(0.02); fn(false); wait(0.1) }
    }
}

func end(_ press: Press) {
    switch press {
    case .hold: fn(false)
    case .twice, .scribeTwice: fn(true); wait(0.09); fn(false)
    case .scribe: control(false, with: fnFlag); wait(0.03); fn(false)
    }
}

// MARK: - Other programs

@discardableResult
func run(_ program: String, _ arguments: [String] = [], limit: Double = 60) -> String {
    let process = Process(), pipe = Pipe()
    (process.executableURL, process.arguments, process.standardOutput, process.standardError) = (URL(filePath: program), arguments, pipe, pipe)
    do { try process.run() } catch { return "\(program) does not start: \(error)" }
    DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if process.isRunning { process.terminate() } }
    let said = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

@discardableResult
func shell(_ line: String, limit: Double = 60) -> String { run("/bin/bash", ["-c", line], limit: limit) }

/// Whether the loudspeaker is muted, and nil where it cannot be.
func isMuted() -> Bool? {
    var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var place = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, &size, &device) == noErr else { return nil }
    place = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    var value = UInt32(0); size = 4
    return AudioObjectGetPropertyData(device, &place, 0, nil, &size, &value) == noErr ? value != 0 : nil
}
