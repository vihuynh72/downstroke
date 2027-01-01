import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.icon
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit openwhisper", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// A word being written, without letters: three strokes on a line, and the cursor behind them.
    static let icon = {
        let icon = NSImage(data: Data(#"""
            <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18">
            <path d="M2 9H4V14H2ZM6 6H8V14H6ZM10 10H12V14H10ZM14.5 3H16V16H14.5Z"/></svg>
            """#.utf8))
        icon?.isTemplate = true
        icon?.accessibilityDescription = "openwhisper"
        return icon
    }()
}
