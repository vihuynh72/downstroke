import AppKit
import DictationKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private lazy var dictating = Dictating()
    private lazy var panel = Panel(model: PanelModel(archive: dictating.archive, settings: Settings(archive: dictating.archive)))

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.icon
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        statusItem = item
        dictating.onText = { [panel] in panel.model.look() }
        panel.model.onCorrection = { [learner = dictating.learner] written, now in Task { await learner.learn(from: written, to: now) } }
    }

    @objc private func togglePanel() { panel.toggle(under: statusItem?.button) }

    /// A full menu bar hides the sign. Whoever opens the app once more wants to see something.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.open(under: statusItem?.button)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        panel.model.finish()
        ClaudeProcess.endAll()
    }

    /// A word being written, without letters: three strokes on a line, and the cursor behind them.
    static let icon = {
        let icon = NSImage(data: Data(#"""
            <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18">
            <path d="M2 9.5L4 8V14H2ZM6 6.5L8 5V14H6ZM10 10.5L12 9V14H10ZM15 3H16V16H15Z"/></svg>
            """#.utf8))
        icon?.isTemplate = true
        icon?.accessibilityDescription = "Downstroke"
        return icon
    }()
}
