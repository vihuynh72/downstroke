import ApplicationServices

/// What the window around the cursor shows, as text: the messages above a reply, the page beside a form, the document.
public enum OpenText {
    /// In the order in which a person reads it. When it does not all fit, what is in view counts more than what has scrolled away, and
    /// what is near the cursor more than what is far from it. In a chat, "Me:" stands before what the person has written themselves.
    ///
    /// Empty for a place that keeps passwords, and where the app does not say what it shows. It asks the app many short questions, so
    /// keep it away from the main thread.
    public static func read(_ place: Place, isChat: Bool = false, atMost length: Int = 8_000, within time: Duration = .milliseconds(300)) -> String {
        guard place.field != .password, let window = place.home?.node else { return "" }
        // Where nobody can write, the whole page has the keyboard.
        return read(ScreenNode(element: window), cursor: place.field == .noField ? nil : focus(of: place), isChat: isChat, atMost: length, until: .now + time)
    }

    /// What is selected, also where nobody can write, such as on a page or in a terminal. Empty when nothing is, or the app does not say.
    public static func selection(in place: Place) -> String {
        guard let window = place.home?.node, let focus = focus(of: place),
              way(to: focus, in: ScreenNode(element: window), until: .now + .milliseconds(100)) != nil else { return "" }
        return focus.selection ?? ""
    }

    /// What had the keyboard in that place or, where the app did not name it, has it now. Nil when nobody may read it.
    private static func focus(of place: Place) -> ScreenNode? {
        var pid: pid_t = 0
        guard place.field != .password, let window = place.home?.node, AXUIElementGetPid(window, &pid) == .success else { return nil }
        let focus = place.element.map { ScreenNode(element: $0.node) } ?? ScreenNode(element: AXUIElementCreateApplication(pid)).node(kAXFocusedUIElementAttribute)
        return focus?.look() == nil ? nil : focus
    }

    static func read<Node: TextNode>(_ window: Node, cursor: Node?, isChat: Bool, atMost length: Int = 8_000, until end: ContinuousClock.Instant) -> String {
        var walk = Walk<Node>(room: length, end: end)
        walk.read(window, cursor: cursor)
        return text(of: walk.pieces, isChat: isChat)
    }

    /// From the window down to something that stands in it. Nil when that is in another window, to which the person has gone meanwhile.
    static func way<Node: TextNode>(to node: Node, in window: Node, until end: ContinuousClock.Instant) -> [Step<Node>]? {
        var way: [Step<Node>] = [], node = node
        while node != window {
            guard .now < end, let parent = node.parent, let look = parent.look() else { return nil }
            way.append(Step(index: look.children.firstIndex(of: node) ?? look.children.count, role: look.role, frame: look.frame, all: look.children))
            node = parent
        }
        return way.reversed()
    }

    /// A part of a window, all that lies in it, and the number of the one that is meant.
    struct Step<Node> { let index: Int, role: String, frame: CGRect, all: [Node] }

    /// Something that is written in one place.
    struct Piece {
        /// The way to it from the window down. In this order it is read.
        let path: [Int]
        let text: String, frame: CGRect
        /// The part of the window that it stands in, clearly wider than itself.
        var column = CGRect.null
        /// The name of a button, a link or a field.
        var isControl = false
    }

    static func text(of pieces: [Piece], isChat: Bool) -> String {
        let pieces = pieces.sorted { $0.path.lexicographicallyPrecedes($1.path) }
        var text = "", last: Piece?
        // The name of a button often says the same as the text on it.
        for piece in pieces where piece.text != last?.text {
            if let last { text += gap(last, piece) }
            text += (isChat && isOwn(piece, among: pieces) ? "Me: " : "") + piece.text
            last = piece
        }
        return text
    }

    /// A link inside a sentence is a piece of its own, and the sentence can go on in the next line.
    private static func gap(_ last: Piece, _ next: Piece) -> String {
        let line = min(last.frame.height, next.frame.height), end = last.text.last!, start = next.text.first!
        guard abs(last.frame.maxY - line - next.frame.minY) < line / 2 else { return "\n" }
        let touches = next.frame.minX < last.frame.maxX + 2
        return end.isWhitespace || start.isWhitespace || touches && (end.isPunctuation || start.isPunctuation) ? "" : " "
    }

    /// What somebody has written themselves stands on the right and has its rows to itself. What others wrote stands on the left.
    private static func isOwn(_ piece: Piece, among all: [Piece]) -> Bool {
        let column = piece.column
        func left(_ p: Piece) -> Double { (p.frame.minX - column.minX) / column.width }
        func isRight(_ p: Piece) -> Bool { left(p) > 0.25 && (column.maxX - p.frame.maxX) / column.width < 0.12 }
        guard !column.isNull, !piece.isControl, isRight(piece) else { return false }
        let others = all.filter { !$0.isControl && $0.frame.minX >= column.minX && $0.frame.maxX <= column.maxX && !isRight($0) }
        return others.contains { $0.column == column && left($0) < 0.15 }
            && !others.contains { $0.frame.minY < piece.frame.maxY + 6 && piece.frame.minY - 6 < $0.frame.maxY }
    }
}

/// One element of a window. An app gives it through accessibility, and a test makes it up.
protocol TextNode: Hashable {
    var parent: Self? { get }
    /// Nil for what is nobody's business: a password, and the other tabs of a browser.
    func look() -> (role: String, frame: CGRect, children: [Self])?
    /// What is written in it. Of a long text only what is around its cursor.
    func text(_ role: String, atMost length: Int) -> String?
    /// The rows of a list that can be seen. There can be thousands of others.
    var rowsInView: [Self]? { get }
}

private struct Walk<Node: TextNode> {
    /// What holds for everything inside a part of the window.
    private struct Part {
        /// Only what lies in here is taken. Nil for everything.
        var view: CGRect?
        /// The frames of all the parts around it, the window first.
        var columns: [CGRect] = []
        var scrolls = false, isControl = false

        func inside(_ role: String, _ frame: CGRect) -> Part {
            let scrolls = ["AXScrollArea", "AXWebArea"].contains(role)
            return Part(view: scrolls ? view?.intersection(frame) : view, columns: columns + [frame], scrolls: self.scrolls || scrolls,
                        isControl: isControl || ["AXButton", "AXLink", "AXMenuButton", "AXPopUpButton"].contains(role))
        }
    }

    private(set) var pieces: [OpenText.Piece] = []
    private var room: Int
    private let end: ContinuousClock.Instant
    private var taken: Set<Node> = []
    /// What was taken last from a part that scrolls.
    private var last: Node?

    init(room: Int, end: ContinuousClock.Instant) { (self.room, self.end) = (room, end) }

    /// From the cursor outwards: what stands beside it, then what stands beside that, and so on up to the window. First only what is in
    /// view, and then the rest. Without a cursor it takes the view from the top, and goes on where that ends.
    mutating func read(_ window: Node, cursor: Node?) {
        guard let whole = window.look() else { return }
        var start = cursor, way = cursor.flatMap { OpenText.way(to: $0, in: window, until: end) }
        let hasCursor = way != nil
        if !hasCursor {
            take(window, [], of: Part(view: whole.frame))
            (start, way) = (last, last.flatMap { OpenText.way(to: $0, in: window, until: end) })
        }
        guard let start, let way else { return }
        for view in hasCursor ? [whole.frame, nil] : [nil] {
            // The parts around the cursor, from the window down to where it stands.
            var parts = [Part(view: view)]
            for step in way { parts.append(parts.last!.inside(step.role, step.frame)) }
            take(start, way.map(\.index), of: parts.last!)
            for (level, step) in way.enumerated().reversed() {
                let path = way[..<level].map(\.index)
                // Whoever writes answers what stands above. Whoever reads goes on below.
                for isBackwards in hasCursor ? [true, false] : [false, true] {
                    let beside = isBackwards ? step.all.indices.prefix(step.index).reversed() : Array(step.all.indices.dropFirst(step.index + 1))
                    for i in beside { take(step.all[i], path + [i], of: parts[level + 1], isBackwards: isBackwards) }
                }
            }
        }
    }

    private mutating func take(_ node: Node, _ path: [Int], of part: Part, isBackwards: Bool = false) {
        guard room > 0, .now < end, !taken.contains(node), let (role, frame, children) = node.look() else { return }
        if let view = part.view, frame.width > 0, frame.height > 0, !frame.intersects(view) { return }
        // The columns of a table hold the same cells as its rows, and a toolbar holds the bookmarks of a browser.
        guard !["AXColumn", "AXListMarker", "AXScrollBar", "AXToolbar", "AXMenu"].contains(role) else { return }
        let isText = ["AXStaticText", "AXTextArea", "AXTextField", "AXComboBox"].contains(role)
        if !isText, !children.isEmpty {
            var all = Array(children.enumerated())
            if part.view != nil, all.count > 50, let rows = node.rowsInView.map(Set.init), !rows.isEmpty { all = all.filter { rows.contains($0.element) } }
            for (i, child) in isBackwards ? all.reversed() : all { take(child, path + [i], of: part.inside(role, frame), isBackwards: isBackwards) }
            return
        }
        guard let text = node.text(role, atMost: room)?.trimmingCharacters(in: .newlines), text.contains(where: { !$0.isWhitespace }) else { return }
        let fitting = String(isBackwards ? text.suffix(room) : text.prefix(room))
        pieces.append(.init(path: path, text: fitting, frame: frame, column: part.columns.last { $0.width >= max(250, frame.width * 1.5) } ?? .null,
                            isControl: part.isControl || !isText))
        room -= fitting.count + 1
        taken.insert(node)
        if part.scrolls { last = node }
    }
}

struct ScreenNode: TextNode {
    let element: AXUIElement

    var parent: ScreenNode? { node(kAXParentAttribute) }
    var rowsInView: [ScreenNode]? { (copy(kAXVisibleRowsAttribute) as? [AXUIElement])?.map(ScreenNode.init) }

    /// All in one request, because every request is a trip to the other app.
    func look() -> (role: String, frame: CGRect, children: [ScreenNode])? {
        // An app that hangs must not hold up the person.
        AXUIElementSetMessagingTimeout(element, 0.2)
        var out: CFArray?
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute]
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &out) == .success, let v = out as? [AnyObject], v.count == keys.count,
              let role = v[0] as? String, ![kAXSecureTextFieldSubrole, "AXTabButton"].contains(v[1] as? String) else { return nil }
        var frame = CGRect.zero
        if CFGetTypeID(v[2]) == AXValueGetTypeID() { AXValueGetValue(v[2] as! AXValue, .cgPoint, &frame.origin) }
        if CFGetTypeID(v[3]) == AXValueGetTypeID() { AXValueGetValue(v[3] as! AXValue, .cgSize, &frame.size) }
        return (role, frame, (v[4] as? [AXUIElement] ?? []).map(ScreenNode.init))
    }

    func text(_ role: String, atMost length: Int) -> String? {
        // A terminal can hold millions of letters.
        if role == kAXTextAreaRole, let count = copy(kAXNumberOfCharactersAttribute) as? Int, count > length {
            var caret = CFRange(), out: CFTypeRef?
            if let value = copy(kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() { AXValueGetValue(value as! AXValue, .cfRange, &caret) }
            var wanted = CFRange(location: max(0, min(caret.location - length * 3 / 4, count - length)), length: length)
            guard let value = AXValueCreate(.cfRange, &wanted),
                  AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, value, &out) == .success else { return nil }
            return out as? String
        }
        return [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].lazy.compactMap { copy($0) as? String }.first { !$0.isEmpty }
    }

    var selection: String? {
        if let text = copy(kAXSelectedTextAttribute) as? String, !text.isEmpty { return text }
        // On a page it goes from mark to mark.
        var text: CFTypeRef?
        guard let marks = copy(kAXSelectedTextMarkerRangeAttribute) else { return nil }
        AXUIElementCopyParameterizedAttributeValue(element, kAXStringForTextMarkerRangeParameterizedAttribute as CFString, marks, &text)
        return text as? String
    }

    func copy(_ key: String) -> AnyObject? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &out) == .success ? out : nil
    }

    func node(_ key: String) -> ScreenNode? {
        guard let value = copy(key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return ScreenNode(element: value as! AXUIElement)
    }
}
