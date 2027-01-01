import AppKit

@main
enum App {
    @MainActor static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        // The application does not keep its delegate.
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}
