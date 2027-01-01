import AppKit
import DictationKit
import SwiftUI

/// The bar at the bottom of the screen on which somebody works. It is there only while it has something to show, and never takes
/// the keyboard away from the app in front.
@MainActor
final class Bar {
    let model: BarModel
    /// A click on it, while it waits for one.
    var onClick = {}
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private static let size = NSSize(width: 480, height: 56)

    init(meter: VoiceMeter) {
        model = BarModel(meter: meter)
        (panel.backgroundColor, panel.isOpaque, panel.hasShadow) = (.clear, false, false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Above the Dock, and above an app that fills the screen.
        panel.level = .popUpMenu
        panel.contentView = NSHostingView(rootView: BarView(bar: model).frame(width: Self.size.width, height: Self.size.height)
            .onTapGesture { [weak self] in self?.onClick() })
    }

    func show(_ state: BarModel.State) {
        model.state = state
        guard state != .hidden else { return panel.orderOut(nil) }
        // Only hands-free there is something to click on.
        if case .listening(_, _?) = state { panel.ignoresMouseEvents = false } else { panel.ignoresMouseEvents = true }
        guard !panel.isVisible, let screen = NSScreen.main else { return }
        // A Dock that is always there keeps its place.
        panel.setFrame(NSRect(x: screen.frame.midX - Self.size.width / 2, y: screen.visibleFrame.minY,
                              width: Self.size.width, height: Self.size.height), display: true)
        panel.orderFrontRegardless()
    }
}
