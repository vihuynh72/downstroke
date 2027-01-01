import ApplicationServices

/// Where the keyboard is, and what stands there.
public struct Place: Sendable {
    /// A window or a field itself. It stays the same when its title changes, which terminals and browsers do all the time.
    struct Element: Equatable, @unchecked Sendable { let node: AXUIElement }

    public enum Field: Equatable, Sendable {
        /// Of a long text only what is near the cursor, and `after` at least up to the end of the line. Nil where the app does not say.
        case text(before: String?, selection: String, after: String?)
        /// The app says nothing about its fields. Most of these take a paste all the same.
        case unknown
        /// A field for a password, or anything in an app that keeps them. It is never read and never written.
        case password
        /// Something has the keyboard that takes no text.
        case noField
    }

    /// The names of the app and of its window as the person sees them, and the identifier of the app.
    public var app: String, bundle: String, window: String
    /// Also a terminal inside another app. It never says what stands before the cursor.
    public var isTerminal: Bool
    public var field: Field
    /// Whether the field is for one line, such as a search.
    public var isOneLine = false
    /// The page on the web that the field is on. It is there to tell the kind of place, and stays out of the history and every log.
    public var page: URL?
    /// The window and the field itself. Nil where the app does not say.
    var home: Element?, element: Element?
    /// The cursor or what is selected, as the field counts its letters.
    var caret: Range<Int>?
    /// When the keyboard was there.
    var time = ContinuousClock.now

    public init(app: String = "", bundle: String = "", window: String = "", isTerminal: Bool = false, field: Field = .unknown) {
        (self.app, self.bundle, self.window, self.isTerminal, self.field) = (app, bundle, window, isTerminal, field)
    }

    /// The words that are selected.
    public var selection: String { if case .text(_, let selection, _) = field { selection } else { "" } }

    /// Whether this is in another app or another window. Where nobody knows the window, only the app counts.
    func isElsewhere(than other: Place) -> Bool { bundle != other.bundle || home != nil && other.home != nil && home != other.home }

    /// Letters would be shortcuts there, or choose something in a list.
    private static let takesNoText: Set = [
        kAXWindowRole, kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXMenuRole, kAXMenuItemRole,
        kAXMenuBarRole, kAXMenuBarItemRole, kAXTableRole, kAXOutlineRole, kAXListRole, kAXBrowserRole, kAXRowRole, kAXStaticTextRole, kAXImageRole,
        kAXSliderRole, kAXToolbarRole, kAXTabGroupRole, kAXDisclosureTriangleRole, "AXLink", "AXWebArea",
    ]

    /// What macOS says about the thing that has the keyboard, and nil for a field that can be read. Only what is on a web page has
    /// `classes`, or in an app that is made of web pages.
    static func field(role: String, subrole: String?, classes: [String]?, isEditable: Bool) -> Field? {
        if subrole == kAXSecureTextFieldSubrole { return .password }
        if isEditable || [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) { return nil }
        // Word and others have a name of their own for their page. On the web everything has its right one.
        return classes != nil || takesNoText.contains(role) ? .noField : .unknown
    }

    static func isTerminal(_ bundle: String, classes: [String]? = nil) -> Bool {
        let bundle = bundle.lowercased()
        return classes?.contains { $0.hasPrefix("xterm") } == true
            || ["terminal", "iterm", "ghostty", "warp", "kitty", "alacritty", "wezterm"].contains(where: bundle.contains)
    }

    /// Goes by a part of the identifier, because one maker has several, such as "com.apple.Passwords" and "com.apple.Passwords.MenuBarExtra".
    static func keepsPasswords(_ bundle: String) -> Bool {
        let bundle = bundle.lowercased()
        return [
            "com.apple.passwords", "keychainaccess", "1password", "onepassword", "bitwarden", "lastpass", "dashlane",
            "keepass", "macpass", "strongbox", ".enpass", "nordpass", "proton.pass", "keepersecurity", "callpod", "roboform",
        ].contains(where: bundle.contains)
    }
}
