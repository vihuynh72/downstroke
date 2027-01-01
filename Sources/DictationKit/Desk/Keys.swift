// Adapted from FlashCUA, live/mac/Sources/Live/Hands.swift (Apache-2.0, Copyright 2026 FlashCUA contributors).
// Changed: only what puts a text into a field is kept, which is cmd+V and typing in pieces, and keys go by the layout of the keyboard.
import AppKit
import Carbon.HIToolbox

/// Marks every event that comes from here, so that whoever listens to the keyboard can tell it from the person's.
public enum HandsMark {
    /// "DIVE" in ASCII, the same as in Clear Dive, so that neither app takes the keys of the other one for the person's.
    public static let value: Int64 = 0x4449_5645
}

/// What the keyboard is set to.
struct Keyboard {
    /// The keys for these letters. Not every keyboard has them where the American one does. Nil when there is none.
    var v: CGKeyCode?, j: CGKeyCode?
    /// An input method such as Telex makes other letters of those that are typed.
    var isPlain: Bool

    /// On the main thread, because macOS ends an app that asks on any other.
    @MainActor static func now() -> Keyboard {
        let input = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let layouts = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()].compactMap { $0?.takeRetainedValue() }
        return Keyboard(
            // Some layouts change while Command is held.
            v: layouts.lazy.compactMap { key(for: "v", holding: cmdKey, on: $0) }.first,
            j: layouts.lazy.compactMap { key(for: "j", on: $0) }.first,
            isPlain: input.flatMap { property(kTISPropertyInputSourceType, of: $0) as? String } == kTISTypeKeyboardLayout as String)
    }

    private static func property(_ key: CFString, of input: TISInputSource) -> AnyObject? {
        TISGetInputSourceProperty(input, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }

    static func key(for letter: String, holding modifiers: Int = 0, on input: TISInputSource) -> CGKeyCode? {
        guard let data = property(kTISPropertyUnicodeKeyLayoutData, of: input) as? Data else { return nil }
        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            return (CGKeyCode(0)...50).first { code in
                var deadKeys: UInt32 = 0, length = 0, units = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, units.count, &length, &units)
                return status == noErr && String(utf16CodeUnits: units, count: length) == letter
            }
        }
    }
}

/// Presses keys and types. Its events go to `post`, which in tests is not macOS.
struct Keys {
    enum Modifier {
        case command, control, shift

        var key: CGKeyCode { CGKeyCode(self == .command ? kVK_Command : self == .control ? kVK_Control : kVK_Shift) }
        var flag: CGEventFlags { self == .command ? .maskCommand : self == .control ? .maskControl : .maskShift }
    }

    let post: (CGEvent) -> Void
    private let source: CGEventSource?

    init(post: @escaping (CGEvent) -> Void) {
        self.post = post
        source = CGEventSource(stateID: .hidSystemState)
        // Otherwise macOS ignores the person's own mouse and keyboard for a moment after each event.
        source?.localEventsSuppressionInterval = 0
    }

    func press(_ key: CGKeyCode, holding modifier: Modifier? = nil) {
        let flags = modifier?.flag ?? []
        // Modifiers are keys of their own. With flags alone macOS goes on believing that they are held.
        if let modifier { send(modifier.key, down: true, flags) }
        usleep(1000)
        send(key, down: true, flags)
        usleep(4000)
        send(key, down: false, flags)
        if let modifier { send(modifier.key, down: false) }
    }

    /// `newLine` presses the key between two lines. Every few hundred letters it asks `isWanted`, and false means that it has stopped.
    func type(_ text: String, newLine: () -> Void, while isWanted: () -> Bool) -> Bool {
        var count = 0
        for (i, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            if i > 0 { newLine() }
            for piece in Self.pieces(of: line) {
                count += 1
                if count % 40 == 0, !isWanted() { return false }
                send(0, down: true, text: piece)
                send(0, down: false, text: piece)
                usleep(1000)
            }
        }
        return true
    }

    /// Takes letters away before the cursor. It asks `isWanted` like `type`.
    func delete(_ count: Int, while isWanted: () -> Bool) -> Bool {
        for i in 1...count {
            if i % 40 == 0, !isWanted() { return false }
            send(CGKeyCode(kVK_Delete), down: true)
            send(CGKeyCode(kVK_Delete), down: false)
            usleep(1000)
        }
        return true
    }

    /// One key can carry at most 20 UTF-16 units. Never half a surrogate pair.
    static func pieces(of text: some StringProtocol) -> [[UInt16]] {
        var pieces: [[UInt16]] = [], rest = Array(text.utf16)[...]
        while !rest.isEmpty {
            var piece = rest.prefix(20)
            if piece.count < rest.count, UTF16.isLeadSurrogate(piece.last!) { piece.removeLast() }
            pieces.append(Array(piece))
            rest = rest.dropFirst(piece.count)
        }
        return pieces
    }

    private func send(_ key: CGKeyCode, down: Bool, _ flags: CGEventFlags = [], text: [UInt16] = []) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        event.flags = flags
        if !text.isEmpty { event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
        event.setIntegerValueField(.eventSourceUserData, value: HandsMark.value)
        post(event)
    }
}
