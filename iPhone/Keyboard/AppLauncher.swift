// Adapted from LocalFlow, Copyright (c) 2026 Zach Latta, MIT License. Changed: only the one address, and shorter.
import UIKit

/// Brings the app to the front. iOS has no call for that in a keyboard, so this looks for the application among those who take its events.
@MainActor
enum AppLauncher {
    private typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void

    static func open(from responder: UIResponder) async -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var next: UIResponder? = responder
        while let now = next {
            if now is UIApplication, now.responds(to: selector) {
                let open = unsafeBitCast(now.method(for: selector), to: Open.self)
                return await withCheckedContinuation { answer in open(now, selector, NSURL(string: "downstroke://talk")!, [:]) { answer.resume(returning: $0) } }
            }
            next = now.next
        }
        return false
    }
}
