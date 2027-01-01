import AppKit

@main
enum App {
    /// What a copy of the app that lives for a moment is started with, to ask macOS for the permission.
    static let asks = "--ask"

    @MainActor static func main() {
        if CommandLine.arguments.contains(asks) { return _ = CGRequestPostEventAccess() }
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        // The application does not keep its delegate.
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}
