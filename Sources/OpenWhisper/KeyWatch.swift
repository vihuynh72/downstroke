import AppKit
import Carbon.HIToolbox
import DictationKit
import Synchronization

/// Marks every event the app posts, so that it can tell its own events from the person's.
enum HandsMark {
    /// "DIVE" in ASCII, the same as in Clear Dive, so that neither app takes the keys of the other one for the person's.
    static let value: Int64 = 0x4449_5645
}

/// Listens to the keyboard in every app and tells what the talk key asks for. It keeps no key from any app.
/// The app has one for as long as it runs.
final class KeyWatch: @unchecked Sendable {
    /// Fn sends this key as well when it was pressed only for a moment.
    private static let globe = 179

    private let isWillowRunning: @Sendable () -> Bool
    private let isHeld: @Sendable (Int) -> Bool
    private let onSign: @Sendable (KeySign) -> Void
    private let rules = Mutex(HoldKey())
    private var talkKey = kVK_Function
    private var tap: CFMachPort?
    private var timer: CFRunLoopTimer?
    private var activity: NSObjectProtocol?
    /// When the person last clicked or pressed a key, in nanoseconds since the Mac started.
    private let lastPress = Atomic<UInt64>(0)

    /// `onSign` runs on the watch's own thread or the main thread, and must return at once.
    init(
        isWillowRunning: @escaping @Sendable () -> Bool = {
            autoreleasepool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.seewillow.WillowMac").isEmpty }
        },
        // The keyboard itself. What the session says can stay "down" when a shortcut of macOS has taken the release.
        isHeld: @escaping @Sendable (Int) -> Bool = { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) },
        onSign: @escaping @Sendable (KeySign) -> Void
    ) {
        self.isWillowRunning = isWillowRunning
        self.isHeld = isHeld
        self.onSign = onSign
    }

    /// Returns false when macOS does not let the app listen, without making it ask. Call it again once the permission is given.
    @MainActor func start() -> Bool {
        // Creating a tap without the permission would make macOS show its own prompt.
        guard CGPreflightListenEventAccess() else { return false }
        guard tap == nil else { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue },
            callback: { _, type, event, watch in
                Unmanaged<KeyWatch>.fromOpaque(watch!).takeUnretainedValue().handle(type, event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard tap != nil else { return false }
        timer = CFRunLoopTimerCreateWithHandler(nil, 0, 5, 0, 0) { _ in self.look() }
        endOnLeaving(NSWorkspace.shared.notificationCenter)
        // macOS lets an app without a window doze, and the key would be late.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Waits for the talk key")
        // On a thread of its own, so that a busy main thread cannot hold up the beginning.
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, self.tap, 0), .commonModes)
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), self.timer, .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    /// Nobody can end a dictation on a Mac that sleeps or belongs to another user at the moment.
    func endOnLeaving(_ center: NotificationCenter) {
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { _ in self.end(.cancel) }
        }
    }

    /// Ends a dictation without a key: with `.finish` after a click on the bar, with `.cancel` when nothing can be heard.
    /// It gives the same sign as the key would, and the next press begins a new one.
    func end(_ sign: KeySign) { take(.end(sign), at: ProcessInfo.processInfo.systemUptime) }

    func handle(_ type: CGEventType, _ event: CGEvent) {
        // While the tap was off, a release can have got lost.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { return look() }
        guard event.getIntegerValueField(.eventSourceUserData) != HandsMark.value else { return }
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode)), withControl = event.flags.contains(.maskControl)
        switch (type, key) {
        case (.flagsChanged, kVK_Function), (.flagsChanged, kVK_RightOption):
            // Not within a dictation, which would miss its end.
            if !rules.withLock({ $0.isListening }) { talkKey = isWillowRunning() ? kVK_RightOption : kVK_Function }
            guard key == talkKey else { return }
            // The common flag of both Option keys stays while the left one is down.
            let isDown = key == kVK_Function ? event.flags.contains(.maskSecondaryFn)
                : event.flags.rawValue & UInt64(NX_DEVICERALTKEYMASK) != 0
            take(isDown ? .press(withControl: withControl) : .release, at: time(of: event))
            // At once, so that macOS has seen the shortest press too, and is believed when its release gets lost.
            if isDown { look() }
        case (.flagsChanged, kVK_Control), (.flagsChanged, kVK_RightControl):
            if withControl { take(.control, at: time(of: event)) }
        case (.flagsChanged, _), (.keyDown, Self.globe):
            break
        default:
            lastPress.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
            // A key that was down before the talk key goes on repeating, which is no shortcut.
            guard type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            take(key == kVK_Escape ? .escape : .other(withControl: withControl), at: time(of: event))
        }
    }

    /// Notices what no event tells: that a tap had no second one, that a release got lost, and that macOS has switched the
    /// watch off, which it does after sleep without a word.
    func look() {
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        take(.look(isHeld: isHeld(talkKey)), at: ProcessInfo.processInfo.systemUptime)
    }

    /// How long the person has not clicked and not pressed a key, other than those for talking.
    var sincePress: Duration { .nanoseconds(DispatchTime.now().uptimeNanoseconds - lastPress.load(ordering: .relaxed)) }

    /// Whether macOS does something of its own when Fn is pressed, such as showing the emoji. An app cannot keep it from that;
    /// the person can, in the settings of the keyboard.
    static var macOSUsesFn: Bool {
        isFnUsed(by: CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString) as? Int)
    }

    /// 0 is "Do Nothing". Without a choice macOS uses the key.
    static func isFnUsed(by setting: Int?) -> Bool { setting != 0 }

    /// Gives the signs with the lock held, so that they arrive in their order. While somebody is heard, the next look comes soon.
    private func take(_ event: HoldKey.Event, at time: TimeInterval) {
        rules.withLock { rules in
            rules.take(event, at: time).forEach(onSign)
            guard let timer else { return }
            CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + (rules.isListening ? 0.05 : 5))
        }
    }

    /// When it happened. A busy Mac tells late, and a long press must not look like a tap because of that.
    private func time(of event: CGEvent) -> TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime, time = Double(event.timestamp) / 1e9
        // Events that a program has made can come without a time.
        return abs(now - time) < 10 ? time : now
    }
}
