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
    /// One window shows the bar, and one feels it. The first has room around it and lets every click through. The second takes every
    /// click in its frame, also where nothing is to be seen, so it is exactly as large as the bar.
    let picture = Bar.window(), touch = Bar.window()
    private var size = CGSize.zero
    private static let width = 480.0

    init(meter: VoiceMeter) {
        model = BarModel(meter: meter)
        picture.ignoresMouseEvents = true
        picture.contentView = NSHostingView(rootView: BarView(bar: model)
            .accessibilityAction { [weak self] in self?.onClick() }
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in
                self?.size = $0
                self?.feel()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        touch.ignoresMouseEvents = false
        touch.contentView = TouchView { [weak self] in self?.onClick() }
    }

    func show(_ state: BarModel.State) {
        model.state = state
        guard state != .hidden else { return [picture, touch].forEach { $0.orderOut(nil) } }
        // An answer is as high as its text, and everything else as the bar. A view of its own knows that at once.
        let height = if case .answer = state { NSHostingView(rootView: BarView(bar: model).frame(width: Self.width)).fittingSize.height } else { BarView.height }
        // It stays on the screen on which it came up. A Dock that is always there keeps its place.
        guard let screen = picture.isVisible ? picture.screen : .main else { return }
        picture.setFrame(NSRect(x: screen.frame.midX - Self.width / 2, y: screen.visibleFrame.minY, width: Self.width,
                                height: min(height + 20, screen.visibleFrame.height)), display: true)
        picture.orderFrontRegardless()
        feel()
    }

    private func feel() {
        guard model.state.takesClicks, picture.isVisible else {
            // The bar changes its size with every picture while somebody talks, and macOS works hard to take away what is gone already.
            if touch.isVisible { touch.orderOut(nil) }
            return
        }
        touch.setFrame(NSRect(x: picture.frame.midX - size.width / 2, y: picture.frame.midY - size.height / 2, width: size.width, height: size.height), display: false)
        touch.orderFrontRegardless()
    }

    private static func window() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (panel.backgroundColor, panel.isOpaque, panel.hasShadow) = (.clear, false, false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Above the Dock, and above an app that fills the screen.
        panel.level = .popUpMenu
        return panel
    }
}

/// Takes the first click as well, which otherwise would only be for the window.
private final class TouchView: NSView {
    private let act: () -> Void

    init(act: @escaping () -> Void) {
        self.act = act
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { act() } }
}
