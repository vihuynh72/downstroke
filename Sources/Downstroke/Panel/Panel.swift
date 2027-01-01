import AppKit
import Carbon.HIToolbox
import DictationKit
import SwiftUI

/// The panel under the sign in the menu bar. It has the keyboard while it is open. The app in front stays in front, and gets its
/// keyboard back as soon as the panel has gone.
@MainActor
final class Panel: NSObject, NSWindowDelegate {
    let model: PanelModel
    private let window = KeyWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    /// The row that was copied stays a moment longer than the rest. By then the keyboard is back already, so nobody has to wait.
    /// It also takes the second click of a double click, which would go to the app below.
    private let receipt = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var isOpen = false
    private var clicks: Any?
    private var closed = Date.distantPast

    init(model: PanelModel) {
        self.model = model
        super.init()
        for window in [window, receipt] {
            (window.backgroundColor, window.isOpaque, window.hasShadow, window.level) = (.clear, false, true, .popUpMenu)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        }
        (window.title, window.delegate) = ("Downstroke", self)
        window.press = { [weak self] in self?.press($0) ?? false }
        model.onLeave = { [weak self] in self?.close() }
        model.onCopy = { [weak self] in
            self?.leave(a: $0)
            self?.close()
        }
    }

    /// macOS takes a click on the sign for one elsewhere first, so an open panel has just closed when this is called.
    func toggle(under sign: NSView?) {
        if isOpen { close() } else if Date.now > closed + 0.5 { open(under: sign) }
    }

    func open(under sign: NSView?) {
        guard !isOpen, let screen = sign?.window?.screen ?? NSScreen.main else { return }
        isOpen = true
        receipt.orderOut(nil)
        model.begin()
        window.contentView = NSHostingView(rootView: PanelView(panel: model))
        window.setFrame(Self.place(under: sign?.window?.frame, on: screen.visibleFrame), display: true)
        window.makeKeyAndOrderFront(nil)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }

    private func close() {
        // Going away it stops being the one with the keyboard, which brings it here once more.
        guard isOpen else { return }
        clicks.map(NSEvent.removeMonitor)
        (isOpen, clicks, closed) = (false, nil, .now)
        window.orderOut(nil)
        model.end()
        // Whoever has opened the app itself has brought it to the front, and there it has nothing else to show.
        if NSApp.isActive { NSWorkspace.shared.menuBarOwningApplication?.activate(from: .current) }
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// In the middle under the sign, and whole on its screen. In a full menu bar the sign lies somewhere outside.
    static func place(under sign: NSRect?, on screen: NSRect) -> NSRect {
        let sign = sign.flatMap { (screen.minX...screen.maxX).contains($0.midX) ? $0 : nil }
        let size = PanelView.size, top = min(sign?.minY ?? screen.maxY, screen.maxY) - 6
        let x = max(screen.minX + 8, min(sign?.midX ?? screen.maxX, screen.maxX - 8 - size.width / 2) - size.width / 2)
        return NSRect(x: x, y: max(top, screen.minY + size.height) - size.height, width: size.width, height: size.height)
    }

    private func leave(a row: Dictation) {
        guard let place = model.places[row.id] else { return }
        // Return also takes a row that was scrolled out of the list.
        let y = max(PanelView.top, min(place.minY, PanelView.size.height - PanelView.bottom - RowView.height))
        receipt.contentView = NSHostingView(rootView: Receipt(text: row.text))
        receipt.setFrame(NSRect(x: window.frame.minX + place.minX, y: window.frame.maxY - y - RowView.height, width: place.width, height: RowView.height), display: true)
        receipt.orderFrontRegardless()
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            receipt.orderOut(nil)
        }
    }

    // MARK: - Keys

    /// What is not for the panel goes to the field that has the cursor.
    private func press(_ event: NSEvent) -> Bool {
        let field = window.firstResponder as? NSTextView
        // A word that is not finished yet belongs to the input method, and so do its keys.
        guard field?.hasMarkedText() != true else { return false }
        // Somebody who goes through the buttons with the keyboard presses them with Return or Space.
        let isOnAButton = field == nil && window.firstResponder !== window && window.firstResponder !== window.contentView
        if let key = Self.key(of: event), !isOnAButton || ![.take, .open].contains(key), model.press(key, isHeld: event.isARepeat) { return true }
        guard event.modifierFlags.contains(.command), let letter = event.charactersIgnoringModifiers else { return false }
        if letter == "q" { NSApp.terminate(nil) }
        // An app without a menu has no Edit menu, and without one these do nothing.
        let edits = ["v": #selector(NSText.paste), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut), "a": #selector(NSText.selectAll)]
        let isBack = event.modifierFlags.contains(.shift)
        if letter.lowercased() == "z", let undo = field?.undoManager, isBack ? undo.canRedo : undo.canUndo {
            isBack ? undo.redo() : undo.undo()
            // SwiftUI would go on with the text from before.
            field?.didChangeText()
            return true
        }
        return edits[letter].map { field?.tryToPerform($0, with: self) == true } ?? false
    }

    static func key(of event: NSEvent) -> PanelModel.Key? {
        switch (event.modifierFlags.intersection([.command, .option, .shift, .control]), Int(event.keyCode)) {
        case ([], kVK_UpArrow): .up
        case ([], kVK_DownArrow): .down
        case ([], kVK_PageUp): .pageUp
        case ([], kVK_PageDown): .pageDown
        case ([], kVK_Return), ([], kVK_ANSI_KeypadEnter): .take
        case ([], kVK_Space): .open
        case ([], kVK_Escape): .leave
        case (.command, kVK_Delete): .delete
        case (.command, _): ["p": .play, "e": .correct, "z": .undo, "o": .file, ",": .settings][event.charactersIgnoringModifiers]
        default: nil
        }
    }
}

/// Without a title, and still one that takes the keyboard.
private final class KeyWindow: NSPanel {
    var press: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { true }

    /// What somebody types stays as it is. macOS makes a long dash of two short ones, and other words of names it does not know.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        defer { (firstResponder as? NSTextView)?.enabledTextCheckingTypes = 0 }
        return super.makeFirstResponder(responder)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type != .keyDown || !press(event) { super.sendEvent(event) }
    }

    /// Keys with Command come here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { press(event) || super.performKeyEquivalent(with: event) }
}
