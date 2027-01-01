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
    private static let width = 480.0

    init(meter: VoiceMeter) {
        model = BarModel(meter: meter)
        (panel.backgroundColor, panel.isOpaque, panel.hasShadow) = (.clear, false, false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Above the Dock, and above an app that fills the screen.
        panel.level = .popUpMenu
        panel.contentView = NSHostingView(rootView: BarView(bar: model).onTapGesture { [weak self] in self?.onClick() }.frame(maxWidth: .infinity, maxHeight: .infinity))
    }

    func show(_ state: BarModel.State) {
        model.state = state
        guard state != .hidden else { return panel.orderOut(nil) }
        panel.ignoresMouseEvents = switch state {
        case .listening(_, _?), .notice(_, _, isButton: true), .answer: false
        default: true
        }
        // An answer is as high as its text, and everything else as the bar. A view of its own knows that at once.
        let height = if case .answer = state { NSHostingView(rootView: BarView(bar: model)).fittingSize.height } else { BarView.height }
        // It stays on the screen on which it came up. A Dock that is always there keeps its place.
        guard let screen = panel.isVisible ? panel.screen : .main else { return }
        panel.setFrame(NSRect(x: screen.frame.midX - Self.width / 2, y: screen.visibleFrame.minY, width: Self.width, height: height + 20), display: true)
        panel.orderFrontRegardless()
    }
}
