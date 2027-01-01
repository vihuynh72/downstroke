import AppKit
import Testing
@testable import OpenWhisper

@MainActor @Suite struct AppDelegateTests {
    /// An icon that could not be read would leave an empty place in the menu bar, and no way to quit.
    @Test func hasAnIconThatFollowsTheMenuBar() throws {
        let icon = try #require(AppDelegate.icon)
        #expect(icon.isTemplate && icon.size == NSSize(width: 18, height: 18))
    }
}
