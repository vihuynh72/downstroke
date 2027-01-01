import AppKit
import Carbon.HIToolbox
import DictationKit
import Synchronization

/// Listens to the keyboard in every app and tells what the keys ask for. It keeps none of them from the app in front, apart from
/// Escape while that is wanted. The app has one for as long as it runs.
final class KeyWatch: @unchecked Sendable {
    /// What it needs of the Mac. Tests bring their own.
    struct Mac: Sendable {
        var isWillowRunning: @Sendable () -> Bool = {
            autoreleasepool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.seewillow.WillowMac").isEmpty }
        }
        var isLocked: @Sendable () -> Bool = { session("CGSSessionScreenIsLocked") as? Bool ?? false }
        /// While a password is being typed, macOS tells no app about keys. A terminal can ask for that all the time.
        var hidesKeys: @Sendable () -> Bool = { session("kCGSSessionSecureInputPID") != nil }
        /// The keyboard itself. What the session says can stay "down" when a shortcut of macOS has taken the release.
        var isHeld: @Sendable (Int) -> Bool = { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
        /// The display stays on for as long as somebody keeps what this returns.
        var stayAwake: @Sendable () -> NSObjectProtocol = {
            ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Somebody is talking")
        }

        private static func session(_ entry: String) -> Any? {
            autoreleasepool { (CGSessionCopyCurrentDictionary() as? [String: Any])?[entry] }
        }
    }

    /// Fn sends this key as well when it was pressed only for a moment.
    private static let globe = 179
    /// Control, Shift, Command and Option on the left and on the right, and Fn.
    private static let modifiers: UInt64 = 0x80_207F
    private static let leftControlAndCommand = UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICELCMDKEYMASK)

    private let mac: Mac
    private let onSign: @Sendable (KeySign) -> Void
    private let rules = Mutex(HoldKey())
    private var talkKey = kVK_Function
    /// All modifiers that were down since the last moment without any, and when the first of them came, in nanoseconds since the
    /// Mac started.
    private var chord = (keys: UInt64(0), start: UInt64(0))
    private var tap: CFMachPort?
    private var timer: CFRunLoopTimer?
    private var activity: NSObjectProtocol?
    /// There while somebody is heard, because talking with free hands can take longer than the display waits for a key.
    private var awake: NSObjectProtocol?
    @MainActor private var escapeKey: EscapeKey?
    private let isEscapeTaken = Atomic(false)
    /// When the person last clicked or pressed a key, in nanoseconds since the Mac started.
    private let lastPress = Atomic<UInt64>(0)

    /// `onSign` runs on the watch's own thread or the main thread, and must return at once.
    init(mac: Mac = Mac(), onSign: @escaping @Sendable (KeySign) -> Void) {
        self.mac = mac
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
        // At once, because macOS keeps such news back from an app that is not in front.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(leave), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        escapeKey = EscapeKey { self.take(.escape, at: ProcessInfo.processInfo.systemUptime) }
        escapeKey?.isTaken = takesEscape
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

    /// Nobody can end a dictation on a Mac that sleeps, is locked or belongs to another user at the moment.
    func endOnLeaving(_ center: NotificationCenter) {
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(leave), name: name, object: nil)
        }
    }

    @objc private func leave() { end(.cancel) }

    /// While it is set, Escape gives `cancel` and does not reach the app in front.
    @MainActor var takesEscape = false {
        didSet {
            isEscapeTaken.store(takesEscape, ordering: .relaxed)
            escapeKey?.isTaken = takesEscape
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
        let time = time(of: event)
        if type == .flagsChanged { follow(event.flags, at: time) }
        switch (type, key) {
        case (.flagsChanged, kVK_Function), (.flagsChanged, kVK_RightOption):
            // The common flag of both Option keys stays while the left one is down.
            let isDown = key == kVK_Function ? event.flags.contains(.maskSecondaryFn)
                : event.flags.rawValue & UInt64(NX_DEVICERALTKEYMASK) != 0
            if !rules.withLock({ $0.isListening }) {
                // On the lock screen anybody could talk into the app behind it.
                guard isDown, !mac.isLocked() else { return }
                // Not within a dictation, which would miss its end.
                talkKey = mac.isWillowRunning() ? kVK_RightOption : kVK_Function
            }
            guard key == talkKey else { return }
            take(isDown ? .press(withControl: withControl) : .release, at: time)
            // At once, so that macOS has seen the shortest press too, and is believed when its release gets lost.
            if isDown { look() }
        case (.flagsChanged, kVK_Control), (.flagsChanged, kVK_RightControl):
            if withControl { take(.control, at: time) }
        case (.flagsChanged, _), (.keyDown, Self.globe):
            break
        // The hot key tells of it, and the app in front does not get it.
        case (.keyDown, kVK_Escape) where isEscapeTaken.load(ordering: .relaxed):
            break
        default:
            lastPress.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
            // A key that was down before the talk key goes on repeating, which is no shortcut.
            guard type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            take(.other(withControl: withControl), at: time)
        }
    }

    /// The left Control and Command key, pressed together and let go, ask for the last text once more. With any other key or a
    /// click in between they were a shortcut, and while Willow Voice runs they belong to it.
    private func follow(_ flags: CGEventFlags, at time: TimeInterval) {
        let down = flags.rawValue & Self.modifiers
        if chord.keys == 0 { chord.start = DispatchTime.now().uptimeNanoseconds }
        chord.keys |= down
        // Nobody can know then whether another key follows, so it counts as a shortcut.
        if down == Self.leftControlAndCommand, mac.hidesKeys() { chord.keys = .max }
        guard down == 0 else { return }
        if chord.keys == Self.leftControlAndCommand, lastPress.load(ordering: .relaxed) < chord.start,
           !mac.isWillowRunning(), !mac.isLocked() { take(.again, at: time) }
        chord.keys = 0
    }

    /// Notices what no event tells: that a tap had no second one, that a release got lost, and that macOS has switched the
    /// watch off, which it does after sleep without a word.
    func look() {
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        take(.look(isHeld: mac.isHeld(talkKey)), at: ProcessInfo.processInfo.systemUptime)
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
            if rules.isListening != (awake != nil) { awake = rules.isListening ? mac.stayAwake() : nil }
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
