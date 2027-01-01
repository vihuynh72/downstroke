import ApplicationServices

/// How far macOS lets this app read the fields of other apps and write into them.
public enum Reach: Sendable {
    case nothing
    /// Since macOS 27.3 a person can choose single apps. Whatever is written into any other one is lost without a word.
    case chosenApps
    case everything

    /// Nobody is asked anything because of this. A person can change it at any time, so look again instead of keeping the answer.
    public static var now: Reach {
        let isTrusted = AXIsProcessTrusted()
        var isTrustedForAll = isTrusted
        if #available(macOS 27.3, *) { isTrustedForAll = covers(kAXTrustedCheckTargetAllApplications as String) }
        // macOS goes on giving a program the first no for as long as it runs. Only when it is asked for real does it look again, and
        // once all apps are allowed, nobody is shown a question because of that.
        return Reach(isTrusted: isTrusted, isTrustedForAll: isTrustedForAll, canPost: CGPreflightPostEventAccess() || isTrustedForAll && CGRequestPostEventAccess())
    }

    /// Whether the app with this identifier can be read and written.
    public static func covers(_ bundle: String) -> Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: bundle] as CFDictionary)
    }

    /// macOS calls an app trusted from the first chosen app on. And without leave to post events its keys are dropped.
    init(isTrusted: Bool, isTrustedForAll: Bool, canPost: Bool) {
        self = !isTrusted ? .nothing : !isTrustedForAll ? .chosenApps : canPost ? .everything : .nothing
    }
}
