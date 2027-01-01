import DictationKit
import Foundation
import Testing

@Suite struct PlaceKindTests {
    @Test(arguments: [
        ("com.anthropic.claudefordesktop", PlaceKind.prompt), ("com.openai.codex", .prompt), ("com.microsoft.VSCode", .prompt), ("com.todesktop.230313mzl4w4u92", .prompt),
        ("com.exafunction.windsurf", .prompt), ("com.apple.mail", .mail), ("com.apple.MobileSMS", .chat), ("com.tinyspeck.slackmacgap", .chat), ("com.apple.dt.Xcode", .code),
        ("com.apple.Notes", .text), ("com.google.Chrome", .text), ("", .text),
    ]) func goesByTheApp(bundle: String, kind: PlaceKind) { #expect(PlaceKind(bundle: bundle, window: "claude", page: nil) == kind) }

    /// Most of what is said into a terminal is meant for an AI tool in it.
    @Test(arguments: [
        ("com.apple.Terminal", "web — ✳ Fix the login — claude — 120×40", PlaceKind.promptInTerminal), ("com.mitchellh.ghostty", "⠂ Fix the login", .promptInTerminal),
        ("com.googlecode.iterm2", "codex (node)", .promptInTerminal), ("com.apple.Terminal", "web — -zsh — 80×24", .shell), ("com.apple.Terminal", "claude — -zsh — 80×24", .shell),
        ("com.mitchellh.ghostty", "~/notes/claude", .shell), ("com.superset.desktop", "web", .promptInTerminal),
    ]) func looksWhatRunsInATerminal(bundle: String, window: String, kind: PlaceKind) { #expect(PlaceKind(bundle: bundle, window: window, page: nil) == kind) }

    @Test func aTerminalInAnotherAppIsOneToo() {
        #expect(PlaceKind(Place(bundle: "com.microsoft.VSCode", window: "app.ts", isTerminal: true)) == .promptInTerminal)
        #expect(PlaceKind(Place(bundle: "com.example.editor", isTerminal: true)) == .shell)
    }

    /// Many apps are made of a page. Their own kind counts when the page says nothing.
    @Test func aPlaceKnowsItsPage() {
        var place = Place(bundle: "com.tinyspeck.slackmacgap")
        place.page = URL(string: "https://example.com/help")
        #expect(PlaceKind(place) == .chat)
        place.page = URL(string: "https://mail.google.com/mail/u/0/")
        #expect(PlaceKind(place) == .mail)
        (place.bundle, place.page, place.isTerminal) = ("com.google.Chrome", URL(string: "https://example.com/console"), true)
        #expect(PlaceKind(place) == .shell)
    }

    @Test(arguments: [
        ("https://mail.google.com/mail/u/0/#inbox", PlaceKind.mail), ("https://claude.ai/new", .prompt), ("https://www.chatgpt.com/", .prompt), ("https://github.com/copilot?ref=nav", .prompt),
        ("https://github.com/copilotkit/app/issues/1", .text), ("https://github.com/acme/app/issues/1", .text), ("https://acme.slack.com/archives/C1", .chat), ("https://notslack.com", .text),
        ("https://www.linkedin.com/messaging/thread/1/", .chat), ("https://www.linkedin.com/feed/", .text), ("about:blank", .text),
    ]) func inABrowserThePageDecides(page: String, kind: PlaceKind) { #expect(PlaceKind(bundle: "com.google.Chrome", window: "Claude", page: URL(string: page)) == kind) }
}
