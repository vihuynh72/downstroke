import Foundation

/// What programs need to know that are started from an app.
public enum Shell {
    /// The variables of this app. Those of Claude Code and of the API stay out: with a key among them, the key would pay and
    /// not the plan.
    public static var withoutKeys: [String: String] {
        ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
    }
}
