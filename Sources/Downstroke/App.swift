import AppKit
import DictationKit

@main
enum App {
    /// What a copy of the app that lives for a moment is started with: to ask macOS for the permission, and to say how far it goes.
    static let asks = "--ask", looks = "--look"
    /// What a copy that takes over during the first start is started with.
    static let setsUp = "--set-up"

    @MainActor static func main() {
        if CommandLine.arguments.contains(asks) { return _ = CGRequestPostEventAccess() }
        if CommandLine.arguments.contains(looks) { return print(Reach.now, terminator: "") }
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        // The application does not keep its delegate.
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}
