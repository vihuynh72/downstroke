import SwiftUI
import UIKit

/// The letters, numbers and signs. One view for all of them, because fast thumbs overlap: a second finger comes down before the first
/// one is up, and then the first letter counts at once.
final class KeysView: UIView {
    enum Act: Equatable {
        case press(Board.Key)
        /// While somebody holds the delete key, first letter by letter and then word by word.
        case deleteWord
        /// The finger moves on the space bar, and the cursor moves along.
        case moveCursor(Int)
    }

    var onAct: (Act) -> Void = { _ in }
    var page = Board.Page.letters { didSet { if page != oldValue { layOut() } } }
    var shift = Board.Shift.off { didSet { if shift != oldValue { layOut() } } }
    var showsGlobe = false { didSet { if showsGlobe != oldValue { layOut() } } }
    var extra: [String] = [] { didSet { if extra != oldValue { layOut() } } }
    var enter = "return" { didSet { if enter != oldValue { setNeedsDisplay() } } }

    private struct Finger {
        var place: Board.Place
        var x: CGFloat
        /// Whether it moves the cursor, and whether its key has acted already.
        var movesCursor = false
        var isDone: Bool
    }

    private var board = Board(page: .letters, shift: .off, size: .zero, showsGlobe: false)
    private var fingers: [UITouch: Finger] = [:]
    private var holding: Task<Void, Error>?
    private let bubble = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        (backgroundColor, isMultipleTouchEnabled, contentMode) = (.clear, true, .redraw)
        bubble.font = .systemFont(ofSize: 34)
        (bubble.textAlignment, bubble.textColor, bubble.backgroundColor) = (.center, Ink.ink, Ink.bubble)
        (bubble.layer.cornerRadius, bubble.clipsToBounds, bubble.isHidden) = (10, true, true)
        addSubview(bubble)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: KeysView, _) in view.setNeedsDisplay() }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        layOut()
    }

    private func layOut() {
        board = Board(page: page, shift: shift, size: bounds.size, showsGlobe: showsGlobe, extra: extra)
        accessibilityElements = board.places.map { place in
            let element = UIAccessibilityElement(accessibilityContainer: self)
            (element.accessibilityLabel, element.accessibilityTraits) = (name(of: place.key), .keyboardKey)
            element.accessibilityFrameInContainerSpace = place.frame
            return element
        }
        setNeedsDisplay()
    }

    // MARK: - How it looks

    override func draw(_ rect: CGRect) {
        let pressed = Set(fingers.values.map(\.place.key)), isMoving = fingers.values.contains(where: \.movesCursor)
        for place in board.places {
            (pressed.contains(place.key) ? Ink.pressed : Ink.raised).setFill()
            UIBezierPath(roundedRect: place.frame, cornerRadius: 8.5).fill()
            let colour = isMoving ? Ink.faint : Ink.ink
            switch place.key {
            case .text(let text): draw(text, size: text == text.uppercased() ? 22.5 : 25, colour, in: place.frame)
            case .page(.letters): draw("ABC", size: 18, colour, in: place.frame)
            case .page(.numbers): draw("123", size: 18, colour, in: place.frame)
            case .page(.signs): draw("#+=", size: 15, colour, in: place.frame)
            case .page(.emoji): draw("face.smiling", colour, in: place.frame)
            case .space: if isMoving { draw("arrow.left.and.right", Ink.ink, in: place.frame) }
            case .shift: draw(shift == .locked ? "capslock.fill" : shift == .once ? "shift.fill" : "shift", colour, in: place.frame)
            case .delete: draw("delete.left", colour, in: place.frame)
            case .globe: draw("globe", colour, in: place.frame)
            case .enter: draw(enter, colour, in: place.frame)
            }
        }
    }

    private func draw(_ text: String, size: CGFloat, _ colour: UIColor, in frame: CGRect) {
        let text = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: colour]), room = text.size()
        text.draw(at: CGPoint(x: frame.midX - room.width / 2, y: frame.midY - room.height / 2))
    }

    private func draw(_ icon: String, _ colour: UIColor, in frame: CGRect) {
        let style = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        guard let image = UIImage(systemName: icon, withConfiguration: style)?.withTintColor(colour, renderingMode: .alwaysOriginal) else { return }
        image.draw(at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
    }

    private func name(of key: Board.Key) -> String {
        switch key {
        case .text(let text): text
        case .shift: "Shift"
        case .delete: "Delete"
        case .page(.letters): "Letters"
        case .page(.numbers): "Numbers"
        case .page(.signs): "More signs"
        case .page(.emoji): "Emoji"
        case .globe: "Next keyboard"
        case .space: "Space"
        case .enter: "Return"
        }
    }

    /// A finger covers its key, so the letter shows above it.
    private func showBubble() {
        guard let place = fingers.values.first(where: { if case .text = $0.place.key { !$0.isDone } else { false } })?.place, case .text(let text) = place.key else {
            return bubble.isHidden = true
        }
        bubble.text = text
        let wide = max(46, place.frame.width + 14)
        bubble.frame = CGRect(x: min(max(2, place.frame.midX - wide / 2), bounds.width - wide - 2), y: place.frame.minY - 54, width: wide, height: 52)
        bubble.isHidden = false
    }

    // MARK: - Fingers

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            for other in fingers.keys { finish(other) }
            let point = touch.location(in: self)
            guard let place = board.place(at: point) else { continue }
            // These act as soon as they are touched. A letter waits, because the finger can still slide to the right one.
            let isAtOnce = switch place.key { case .shift, .delete, .page: true; default: false }
            fingers[touch] = Finger(place: place, x: point.x, isDone: isAtOnce)
            UIDevice.current.playInputClick()
            if isAtOnce { onAct(.press(place.key)) }
            if place.key == .delete || place.key == .space { hold(touch, place.key) }
        }
        change()
    }

    private func hold(_ touch: UITouch, _ key: Board.Key) {
        holding?.cancel()
        holding = Task {
            try await Task.sleep(for: .milliseconds(400))
            if key == .space {
                fingers[touch]?.movesCursor = true
                return change()
            }
            for count in 0... {
                guard fingers[touch] != nil else { return }
                onAct(count < 14 ? .press(.delete) : .deleteWord)
                try await Task.sleep(for: .milliseconds(count < 14 ? 90 : 220))
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard var finger = fingers[touch] else { continue }
            let point = touch.location(in: self)
            if finger.movesCursor {
                let steps = Int((point.x - finger.x) / 9)
                guard steps != 0 else { continue }
                finger.x += CGFloat(steps) * 9
                onAct(.moveCursor(steps))
            } else if !finger.isDone, let place = board.place(at: point), case .text = place.key, case .text = finger.place.key {
                finger.place = place
            }
            fingers[touch] = finger
        }
        change()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { finish(touch) }
        change()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        holding?.cancel()
        for touch in touches { fingers[touch] = nil }
        change()
    }

    private func finish(_ touch: UITouch) {
        guard let finger = fingers.removeValue(forKey: touch) else { return }
        holding?.cancel()
        if !finger.isDone, !finger.movesCursor { onAct(.press(finger.place.key)) }
    }

    private func change() {
        showBubble()
        setNeedsDisplay()
    }
}

struct Keys: UIViewRepresentable {
    let model: KeyboardModel

    func makeUIView(context: Context) -> KeysView {
        let view = KeysView()
        view.onAct = { model.onAct($0) }
        return view
    }

    func updateUIView(_ view: KeysView, context: Context) {
        (view.page, view.shift, view.showsGlobe, view.extra, view.enter) = (model.page, model.shift, model.showsGlobe, model.extra, model.enter)
    }
}
