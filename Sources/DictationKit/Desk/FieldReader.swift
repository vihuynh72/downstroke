// Adapted from OsmoDive, Sources/Dive/Screen.swift (MIT, Copyright (c) 2026 Shrey Vaughn).
// Changed: only the field that has the keyboard is read, with what stands around its cursor, and all questions share one time limit.
import AppKit
import Carbon.HIToolbox

/// A place, and what it takes to write there.
struct Spot {
    var place = Place()
    /// How far macOS lets this app into the one that has the keyboard.
    var reach = Reach.everything
    var field: Place.Element?
}

/// Finds the field that has the keyboard, and reads what stands around its cursor. What is in a password field is never read.
final class FieldReader {
    /// Browsers and apps built on them tell about their fields only after they were asked for it once.
    private var asked: [pid_t: ContinuousClock.Instant] = [:]
    /// An app that hangs must not hold up the person, so after this nobody is asked anything.
    private var end = ContinuousClock.now

    /// An app that has the keyboard and hangs could otherwise hold up `holder` for six seconds.
    init() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1) }

    func look() -> Spot {
        end = .now + .milliseconds(100)
        return holder().map(look) ?? Spot()
    }

    /// All that a field holds, also when something else has the keyboard by now.
    /// shortcut: nil for 20,000 letters and more, read only around the last text once people want to be learned from in long documents.
    func text(of field: Place.Element) -> String? {
        end = .now + .milliseconds(100)
        guard (copy(field.node, kAXNumberOfCharactersAttribute) as? Int) ?? 0 < 20_000 else { return nil }
        return copy(field.node, kAXValueAttribute) as? String
    }

    /// The app that has the keyboard. A panel such as Spotlight takes it without coming to the front.
    private func holder() -> NSRunningApplication? {
        var holder: CFTypeRef?, pid: pid_t = 0
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        guard Reach.covers(front.bundleIdentifier ?? ""), copy(AXUIElementCreateApplication(front.processIdentifier), kAXRoleAttribute) != nil,
              AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &holder) == .success,
              let holder, AXUIElementGetPid(holder as! AXUIElement, &pid) == .success else { return front }
        return NSRunningApplication(processIdentifier: pid) ?? front
    }

    func look(at app: NSRunningApplication) -> Spot {
        let bundle = app.bundleIdentifier ?? "", node = AXUIElementCreateApplication(app.processIdentifier)
        var spot = Spot(place: Place(app: app.localizedName ?? "", bundle: bundle, isTerminal: Place.isTerminal(bundle)))
        if !Reach.covers(bundle) { spot.reach = AXIsProcessTrusted() ? .chosenApps : .nothing }
        // Any app can turn secure input on, so it only counts when the one in front does not say what has the keyboard.
        if Place.keepsPasswords(bundle) || IsSecureEventInputEnabled() { spot.place.field = .password }
        // Not even the titles of the windows of a password manager are read. Any other app that was not chosen could make macOS ask.
        guard !Place.keepsPasswords(bundle), spot.reach == .everything else { return spot }
        if let window = element(node, kAXFocusedWindowAttribute) {
            spot.place.home = Place.Element(node: window)
            spot.place.window = copy(window, kAXTitleAttribute) as? String ?? ""
        }
        if let field = element(node, kAXFocusedUIElementAttribute) { read(field, of: app.processIdentifier, into: &spot) } else { wake(app.processIdentifier) }
        return spot
    }

    /// Adds what the thing is that has the keyboard.
    func read(_ field: AXUIElement, of pid: pid_t, into spot: inout Spot) {
        let v = values(of: field, [kAXRoleAttribute, kAXSubroleAttribute, "AXDOMClassList", "AXEditableAncestor"])
        guard let role = v[0] as? String else { return }
        let classes = v[2] as? [String], isEditable = v[3].map { CFGetTypeID($0) == AXUIElementGetTypeID() } == true
        if classes != nil || role == "AXWebArea" { wake(pid) }
        if let kind = Place.field(role: role, subrole: v[1] as? String, classes: classes, isEditable: isEditable) {
            // Some apps draw everything themselves, so that there is nothing in their window. And a browser that was asked only now
            // still says that its page has the keyboard.
            let isGuess = role == kAXWindowRole ? isBare(field) : asked[pid].map { $0.duration(to: .now) < .seconds(3) } == true
            if kind == .password || kind == .noField && !isGuess { spot.place.field = kind }
            return
        }
        spot.field = Place.Element(node: field)
        spot.place.isTerminal = spot.place.isTerminal || Place.isTerminal("", classes: classes)
        // On the web a text that is only there to be read looks the same otherwise.
        spot.place.field = classes != nil && !canBeChanged(field) ? .noField
            : spot.place.isTerminal ? .text(before: nil, selection: "", after: nil) : around(field)
    }

    /// Asks an app for its page. A browser takes about two seconds for that, and asking again would start them anew.
    private func wake(_ pid: pid_t) {
        guard asked[pid] == nil else { return }
        asked[pid] = .now
        let app = AXUIElementCreateApplication(pid)
        // The first is for apps that are made of web pages, the second for browsers.
        if !ask(app, { AXUIElementSetAttributeValue($0, "AXManualAccessibility" as CFString, kCFBooleanTrue) }) {
            _ = ask(app) { AXUIElementSetAttributeValue($0, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        }
    }

    // MARK: Around the cursor

    private func around(_ field: AXUIElement) -> Place.Field {
        var caret = CFRange()
        guard let value = copy(field, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cfRange, &caret) else { return .text(before: nil, selection: "", after: nil) }
        let start = max(0, caret.location - 1000), end = caret.location + caret.length, length = copy(field, kAXNumberOfCharactersAttribute) as? Int ?? end
        var before = text(from: start, count: caret.location - start, in: field), selection = text(from: caret.location, count: caret.length, in: field) ?? ""
        var after = text(from: end, count: min(1000, max(0, length - end)), in: field)
        if let line = line(in: field) {
            (before, after) = (before.map { Self.broken($0, before: line.before) }, line.after)
            if caret.length > 0, length < 20_000, let all = copy(field, kAXValueAttribute) as? String { selection = Self.broken(selection, as: all) }
        }
        return .text(before: before.map(Self.visible), selection: selection, after: after.map(Self.visible))
    }

    private func text(from start: Int, count: Int, in field: AXUIElement) -> String? {
        guard count > 0 else { return "" }
        var range = CFRange(location: start, length: count)
        if let wanted = AXValueCreate(.cfRange, &range), let text = ask(field, kAXStringForRangeParameterizedAttribute, wanted) as? String { return text }
        guard let all = copy(field, kAXValueAttribute) as? NSString, start + count <= all.length else { return nil }
        return all.substring(with: NSRange(location: start, length: count))
    }

    /// What stands on both sides of the cursor in its paragraph. Only web pages know that, and only they need it: some count their
    /// letters without the breaks between paragraphs, and count what is written in an empty field to explain it.
    private func line(in field: AXUIElement) -> (before: String, after: String)? {
        guard let value = copy(field, kAXSelectedTextMarkerRangeAttribute), CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() else { return nil }
        let start = AXTextMarkerRangeCopyStartMarker(value as! AXTextMarkerRange), end = AXTextMarkerRangeCopyEndMarker(value as! AXTextMarkerRange)
        func paragraph(around marker: AXTextMarker) -> AXTextMarkerRange? {
            guard let value = ask(field, "AXParagraphTextMarkerRangeForTextMarker", marker), CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() else { return nil }
            return (value as! AXTextMarkerRange)
        }
        func text(_ from: AXTextMarker, _ to: AXTextMarker) -> String? {
            ask(field, kAXStringForTextMarkerRangeParameterizedAttribute, AXTextMarkerRangeCreate(nil, from, to)) as? String
        }
        // The cursor can stand behind such an explanation as if it was text.
        if let text = ask(field, kAXUIElementForTextMarkerParameterizedAttribute, start), CFGetTypeID(text) == AXUIElementGetTypeID(),
           isToBeEdited(field), !isToBeEdited(text as! AXUIElement) { return ("", "") }
        guard let first = paragraph(around: start), let last = paragraph(around: end),
              let before = text(AXTextMarkerRangeCopyStartMarker(first), start), let after = text(end, AXTextMarkerRangeCopyEndMarker(last)) else { return nil }
        return (before, after)
    }

    /// Puts a break in where the last line begins, if there is none.
    static func broken(_ text: String, before line: String) -> String {
        let rest = text.dropLast(line.count)
        return text.hasSuffix(line) && rest.last?.isNewline == false ? rest + "\n" + line : text
    }

    /// Takes the breaks between paragraphs from the whole text, which has them.
    static func broken(_ text: String, as all: String) -> String {
        let places = all.indices.filter { !all[$0].isNewline }
        guard let found = places.map({ all[$0] }).firstRange(of: text.filter { !$0.isNewline }), !found.isEmpty else { return text }
        return String(all[places[found.lowerBound]...places[found.upperBound - 1]])
    }

    /// Some web pages keep an empty field open with signs that nobody sees.
    static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\u{FEFF}" && $0 != "\u{200B}" }))
    }

    // MARK: Single answers

    /// Whether a window has nothing in it but its title and its buttons.
    private func isBare(_ window: AXUIElement) -> Bool {
        let parts = copy(window, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return parts.allSatisfy { [kAXButtonRole, kAXStaticTextRole].contains(copy($0, kAXRoleAttribute) as? String) }
    }

    private func canBeChanged(_ field: AXUIElement) -> Bool {
        var answer = DarwinBoolean(false)
        return !ask(field) { AXUIElementIsAttributeSettable($0, kAXValueAttribute as CFString, &answer) } || answer.boolValue
    }

    /// Chromium says so in its list, and leaves it out for what nobody has written. WebKit never says it.
    private func isToBeEdited(_ node: AXUIElement) -> Bool {
        var names: CFArray?
        return ask(node) { AXUIElementCopyAttributeNames($0, &names) } && (names as? [String])?.contains("AXEditableAncestor") == true
    }

    /// All in one request, because every request is a trip to the other app.
    private func values(of node: AXUIElement, _ keys: [String]) -> [AnyObject?] {
        var out: CFArray?
        guard ask(node, { AXUIElementCopyMultipleAttributeValues($0, keys as CFArray, [], &out) }),
              let values = out as? [AnyObject], values.count == keys.count else { return Array(repeating: nil, count: keys.count) }
        return values
    }

    private func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = copy(node, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func copy(_ node: AXUIElement, _ key: String) -> AnyObject? {
        var out: CFTypeRef?
        return ask(node) { AXUIElementCopyAttributeValue($0, key as CFString, &out) } ? out : nil
    }

    private func ask(_ node: AXUIElement, _ key: String, _ about: CFTypeRef) -> AnyObject? {
        var out: CFTypeRef?
        return ask(node) { AXUIElementCopyParameterizedAttributeValue($0, key as CFString, about, &out) } ? out : nil
    }

    /// Every question gets the time that is left.
    private func ask(_ node: AXUIElement, _ question: (AXUIElement) -> AXError) -> Bool {
        let left = ContinuousClock.now.duration(to: end) / .seconds(1)
        // macOS counts in thousandths of a second, and less than one of them means no limit.
        guard left > 0.002 else { return false }
        AXUIElementSetMessagingTimeout(node, Float(left))
        return question(node) == .success
    }
}
