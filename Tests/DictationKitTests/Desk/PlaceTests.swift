import ApplicationServices
import Testing
@testable import DictationKit

@Suite struct PlaceTests {
    /// What the apps really say: native fields, Word's page, a page in a browser, and an app that is made of web pages.
    @Test(arguments: [
        ("AXTextField", nil, nil, false, nil), ("AXTextArea", nil, nil, false, nil), ("AXComboBox", nil, nil, false, nil), ("AXTextField", "AXSearchField", nil, false, nil),
        ("AXGroup", nil, [], true, nil), ("AXTextArea", nil, ["ProseMirror"], true, nil), ("AXTextField", "AXSecureTextField", nil, false, .password),
        ("AXTextField", "AXSecureTextField", ["login"], true, .password), ("AXButton", nil, nil, false, .noField), ("AXWebArea", nil, [], false, .noField),
        ("AXGroup", nil, ["canvas"], false, .noField), ("AXOutline", nil, nil, false, .noField), ("AXWindow", "AXStandardWindow", nil, false, .noField),
        ("AXGroup", nil, nil, false, .unknown), ("AXLayoutArea", nil, nil, false, .unknown),
    ] as [(String, String?, [String]?, Bool, Place.Field?)])
    func knowsWhatTakesText(role: String, subrole: String?, classes: [String]?, isEditable: Bool, field: Place.Field?) {
        #expect(Place.field(role: role, subrole: subrole, classes: classes, isEditable: isEditable) == field)
    }

    @Test func knowsTerminalsAlsoInsideOtherApps() {
        for bundle in ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"] { #expect(Place.isTerminal(bundle), "\(bundle)") }
        #expect(Place.isTerminal("com.microsoft.VSCode", classes: ["xterm-helper-textarea"]))
        #expect(!Place.isTerminal("com.microsoft.VSCode", classes: ["inputarea"]) && !Place.isTerminal("com.apple.Notes"))
    }

    @Test func staysOutOfPasswordManagers() {
        for bundle in ["com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
                       "org.keepassxc.keepassxc", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal", "in.sinew.Enpass-Desktop", "com.nordsec.nordpass", "me.proton.pass.electron"] {
            #expect(Place.keepsPasswords(bundle), "\(bundle)")
        }
        for bundle in ["", "com.apple.Safari", "com.google.Chrome", "me.proton.mail"] { #expect(!Place.keepsPasswords(bundle), "\(bundle)") }
    }

    /// Chromium gives "First.Second" for two paragraphs, and only for the cursor the line it stands in.
    @Test func aNewParagraphIsANewLine() {
        #expect(FieldReader.broken("First.Second", before: "Second") == "First.\nSecond" && FieldReader.broken("First.", before: "") == "First.\n")
        #expect(FieldReader.broken("First.\n\nSecond", before: "Second") == "First.\n\nSecond" && FieldReader.broken("First.", before: "First.") == "First.")
        // Of a long paragraph only the end is known.
        #expect(FieldReader.broken("the end", before: "A long way to the end") == "the end" && FieldReader.broken("", before: "") == "")
        #expect(FieldReader.broken("graph.Sec", as: "First paragraph.\n\nSecond") == "graph.\n\nSec" && FieldReader.broken("one", as: "two") == "one" && FieldReader.broken("", as: "two") == "")
        #expect(FieldReader.visible("\u{FEFF}") == "" && FieldReader.visible("a\u{200B}é 👩‍👧") == "aé 👩‍👧")
    }

    /// Safari gives an address, and the window of Chrome a text. Documents and other apps have some too.
    @Test func onlyAPageOnTheWebIsAPage() {
        #expect(FieldReader.web(NSURL(string: "https://example.com/a")) == URL(string: "https://example.com/a") && FieldReader.web("HTTP://localhost:80/" as NSString) != nil)
        for address in ["file:///Users/sam/plan.txt", "vscode-file://vscode-app/index.html", "about:blank", ""] { #expect(FieldReader.web(address as NSString) == nil) }
        #expect(FieldReader.web(nil) == nil && FieldReader.web(7 as NSNumber) == nil)
    }

    /// Titles change all the time, above all those of terminals.
    @Test func aWindowIsKnownAgainWithoutItsTitle() {
        func place(_ bundle: String, _ title: String, _ window: pid_t?) -> Place {
            var place = Place(bundle: bundle, window: title)
            place.home = window.map { Place.Element(node: AXUIElementCreateApplication($0)) }
            return place
        }
        let mine = place("com.apple.Terminal", "zsh", 1)
        #expect(!place("com.apple.Terminal", "✳ claude", 1).isElsewhere(than: mine) && !place("com.apple.Terminal", "zsh", nil).isElsewhere(than: mine))
        #expect(place("com.apple.Terminal", "zsh", 2).isElsewhere(than: mine) && place("com.apple.Notes", "zsh", nil).isElsewhere(than: mine))
    }

    @Test func typesInShortPiecesAndKeepsEveryLetterWhole() {
        let text = String(repeating: "a", count: 19) + "🌊" + String(repeating: "é", count: 50), pieces = Keys.pieces(of: text)
        #expect(pieces.map(\.count) == [19, 20, 20, 12] && pieces.map { String(decoding: $0, as: UTF16.self) }.joined() == text && Keys.pieces(of: "").isEmpty)
    }

    @Test func aPermissionForSomeAppsIsNotOneForAll() {
        #expect(Reach(isTrusted: true, isTrustedForAll: true, canPost: true) == .everything && Reach(isTrusted: true, isTrustedForAll: false, canPost: false) == .chosenApps)
        #expect(Reach(isTrusted: false, isTrustedForAll: false, canPost: false) == .nothing && Reach(isTrusted: true, isTrustedForAll: true, canPost: false) == .nothing)
    }
}
