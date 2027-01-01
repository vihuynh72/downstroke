import AppKit
import Carbon.HIToolbox
import DictationKit
import Testing
@testable import OpenWhisper

/// A keyboard that is only there for the test. Nothing of it reaches the system.
private final class Keyboard: @unchecked Sendable {
    var signs: [KeySign] = []
    var isWillowRunning = false, isLocked = false, hidesKeys = false
    /// What macOS would say about the talk key.
    var isHeld = true
    /// There for as long as the watch keeps the display on.
    weak var awake: NSObject?
    private(set) lazy var watch = KeyWatch(
        mac: .init(
            isWillowRunning: { self.isWillowRunning }, isLocked: { self.isLocked }, hidesKeys: { self.hidesKeys },
            isHeld: { _ in self.isHeld },
            stayAwake: {
                let token = NSObject()
                self.awake = token
                return token
            }),
        onSign: { self.signs.append($0) })
    /// The events of a test happened in the last three seconds.
    private let start = ProcessInfo.processInfo.systemUptime - 3

    func send(_ type: CGEventType, _ key: Int = 0, _ flags: CGEventFlags = [], at time: Double?, mark: Int64 = 0, repeats: Bool = false) {
        let event = CGEvent(source: nil)!
        event.type = type
        event.setIntegerValueField(.keyboardEventKeycode, value: Int64(key))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
        event.setIntegerValueField(.eventSourceUserData, value: mark)
        event.flags = flags
        event.timestamp = time.map { UInt64((start + $0) * 1e9) } ?? 0
        watch.handle(type, event)
    }

    /// Fn, Option or Control goes down or comes up. `flags` are those that macOS sends along.
    func turn(_ key: Int, _ flags: CGEventFlags = [], at time: Double?) { send(.flagsChanged, key, flags, at: time) }
}

@Suite struct KeyWatchTests {
    private let keys = Keyboard()
    private let fn = CGEventFlags.maskSecondaryFn
    private let control = CGEventFlags.maskControl
    /// What macOS sets while the left and the right Option key are down.
    private let left = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
    private let right = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
    private let plain: [KeySign] = [.begin(.dictate), .finish]
    private typealias Key = (code: Int, flags: CGEventFlags)
    private let leftControl = (kVK_Control, CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x1))
    private let leftCommand = (kVK_Command, CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x8))
    private let leftShift = (kVK_Shift, CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x2))

    /// Two keys go down one after the other, something happens, and they come up again in the same order.
    private func together(_ first: Key, _ second: Key, from time: Double = 0, meanwhile: (CGEventFlags) -> Void = { _ in }) {
        let both = first.flags.union(second.flags)
        keys.turn(first.code, first.flags, at: time)
        keys.turn(second.code, both, at: time + 0.05)
        meanwhile(both)
        keys.turn(first.code, second.flags, at: time + 0.4)
        keys.turn(second.code, at: time + 0.45)
    }

    // MARK: Which key it is

    @Test func fnIsTheTalkKey() {
        keys.turn(kVK_Function, fn, at: 0)
        #expect(keys.signs == [.begin(.dictate)])
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == plain)
    }

    @Test func theFlagOfFnAloneIsNotTheKey() {
        for key in [kVK_LeftArrow, kVK_Home, kVK_F5, 160, 179] { keys.send(.keyDown, key, fn, at: 0) }
        // Mission Control sends this one without any key.
        for key in [0, 179] { keys.turn(key, fn, at: 0.1) }
        #expect(keys.signs.isEmpty)
    }

    @Test func theKeyThatFnSendsAsWellDoesNotInterrupt() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Function, at: 0.1)
        keys.send(.keyDown, 179, at: 0.1)
        keys.turn(kVK_Function, fn, at: 0.3)
        keys.turn(kVK_Function, at: 0.4)
        #expect(keys.signs == [.begin(.dictate), .lock])
        #expect(keys.watch.sincePress > .seconds(10))
    }

    @Test func whileWillowRunsItIsTheRightOptionKey() {
        keys.isWillowRunning = true
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Function, at: 0.5)
        keys.turn(kVK_Option, left, at: 0.6)
        keys.turn(kVK_Option, at: 1)
        #expect(keys.signs.isEmpty)
        keys.turn(kVK_RightOption, right, at: 1.1)
        keys.turn(kVK_RightOption, at: 2)
        #expect(keys.signs == plain)
    }

    @Test func lettingGoOfTheRightOptionKeyCountsWhileTheLeftOneIsDown() {
        keys.isWillowRunning = true
        keys.turn(kVK_Option, left, at: 0)
        keys.turn(kVK_RightOption, left.union(right), at: 0.1)
        keys.turn(kVK_RightOption, left, at: 1)
        #expect(keys.signs == plain)
    }

    @Test func theKeyStaysTheSameWithinADictation() {
        keys.isWillowRunning = true
        keys.turn(kVK_RightOption, right, at: 0)
        keys.isWillowRunning = false
        keys.turn(kVK_Function, fn.union(right), at: 0.2)
        keys.turn(kVK_Function, right, at: 0.6)
        keys.turn(kVK_RightOption, at: 1)
        #expect(keys.signs == plain)

        keys.turn(kVK_Function, fn, at: 1.1)
        keys.isWillowRunning = true
        keys.turn(kVK_Function, at: 2)
        #expect(keys.signs == plain + plain)

        keys.turn(kVK_Function, fn, at: 2.1)
        #expect(keys.signs == plain + plain)
    }

    // MARK: Together with other keys

    @Test(arguments: [kVK_Control, kVK_RightControl]) func controlMayComeFirstAndGoFirst(key: Int) {
        keys.turn(key, control, at: 0)
        keys.turn(kVK_Function, control.union(fn), at: 0.1)
        #expect(keys.signs == [.begin(.scribe)])
        keys.turn(key, fn, at: 0.9)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == [.begin(.scribe), .finish])
    }

    @Test func bothKeysMayComeUpAtTheSameMoment() {
        for (first, second) in [(kVK_Control, kVK_Function), (kVK_Function, kVK_Control)] {
            keys.signs = []
            keys.turn(kVK_Function, fn, at: 0)
            keys.turn(kVK_Control, control.union(fn), at: 0.1)
            keys.turn(first, first == kVK_Control ? fn : control, at: 1)
            keys.turn(second, at: 1)
            #expect(keys.signs == [.begin(.dictate), .change(.scribe), .finish])
        }
    }

    @Test func aShortcutIsNoDictation() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(.keyDown, kVK_Home, fn, at: 0.2)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == [.begin(.dictate), .cancel])
    }

    @Test func shiftAndAClickAreNoShortcut() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Shift, fn.union(.maskShift), at: 0.1)
        keys.send(.leftMouseDown, at: 0.2)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == plain)
    }

    @Test func aKeyThatWasDownBeforeDoesNotInterrupt() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(.keyDown, kVK_Delete, at: 0.1, repeats: true)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == plain)
    }

    @Test func controlAndALetterAreTyping() {
        for (time, flags) in [(0, fn), (0.1, []), (0.2, fn), (0.3, [])] { keys.turn(kVK_Function, flags, at: time) }
        keys.turn(kVK_Control, control, at: 1)
        keys.send(.keyDown, kVK_ANSI_C, control, at: 1.1)
        keys.turn(kVK_Control, at: 1.2)
        #expect(keys.signs == [.begin(.dictate), .lock, .change(.scribe), .change(.dictate)])
    }

    // MARK: Escape

    /// The hot key gives the sign, and the app in front does not get the key. So it must not count a second time.
    @MainActor @Test func escapeDoesNotCountHereWhileItIsTaken() {
        keys.watch.takesEscape = true
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(.keyDown, kVK_Escape, fn, at: 0.1)
        #expect(keys.signs == [.begin(.dictate)])
        #expect(keys.watch.sincePress > .seconds(10))
    }

    @MainActor @Test func otherwiseEscapeIsAKeyForTheAppInFront() {
        keys.watch.takesEscape = true
        keys.watch.takesEscape = false
        keys.send(.keyDown, kVK_Escape, at: 0)
        #expect(keys.signs.isEmpty)
        #expect(keys.watch.sincePress < .seconds(10))
    }

    // MARK: The last text once more

    @Test func controlAndCommandAskForTheLastText() {
        // Right after a capital letter.
        keys.turn(kVK_Shift, leftShift.1, at: 0)
        keys.send(.keyDown, kVK_ANSI_A, leftShift.1, at: 0.05)
        keys.turn(kVK_Shift, at: 0.1)
        together(leftControl, leftCommand, from: 0.15)
        together(leftCommand, leftControl, from: 1)
        #expect(keys.signs == [.again, .again])
    }

    @Test func theyAskOnlyOnceBothHaveComeUp() {
        keys.turn(kVK_Control, leftControl.1, at: 0)
        keys.turn(kVK_Command, leftControl.1.union(leftCommand.1), at: 0.1)
        keys.turn(kVK_Control, leftCommand.1, at: 0.2)
        #expect(keys.signs.isEmpty)
        keys.turn(kVK_Command, at: 0.3)
        #expect(keys.signs == [.again])
    }

    @Test func asPartOfAShortcutTheyAskForNothing() {
        together(leftControl, leftCommand) { keys.send(.keyDown, kVK_ANSI_Q, $0, at: 0.1) }
        together(leftControl, leftCommand, from: 0.5) { keys.send(.leftMouseDown, 0, $0, at: 0.6) }
        together(leftControl, leftCommand, from: 1) {
            keys.turn(kVK_Shift, $0.union(leftShift.1), at: 1.1)
            keys.turn(kVK_Shift, $0, at: 1.2)
        }
        #expect(keys.signs.isEmpty)
    }

    @Test func theRestOfALongerShortcutAsksForNothing() {
        let both = leftControl.1.union(leftCommand.1)
        keys.turn(kVK_Shift, leftShift.1, at: 0)
        keys.turn(kVK_Control, leftShift.1.union(leftControl.1), at: 0.1)
        keys.turn(kVK_Command, leftShift.1.union(both), at: 0.2)
        keys.send(.keyDown, kVK_ANSI_4, leftShift.1.union(both), at: 0.3)
        keys.turn(kVK_Shift, both, at: 0.4)
        keys.turn(kVK_Control, leftCommand.1, at: 0.5)
        keys.turn(kVK_Command, at: 0.6)
        #expect(keys.signs.isEmpty)
    }

    @Test func togetherWithFnTheyAskForNothing() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(.keyDown, kVK_Home, fn, at: 0.1)
        keys.turn(kVK_Control, fn.union(leftControl.1), at: 0.5)
        keys.turn(kVK_Command, fn.union(leftControl.1).union(leftCommand.1), at: 0.6)
        keys.turn(kVK_Control, fn.union(leftCommand.1), at: 0.7)
        keys.turn(kVK_Command, fn, at: 0.8)
        keys.turn(kVK_Function, at: 0.9)
        #expect(keys.signs == [.begin(.dictate), .cancel])
    }

    @Test func onlyTheLeftKeysTogetherCount() {
        together((kVK_RightControl, .init(rawValue: CGEventFlags.maskControl.rawValue | 0x2000)), leftCommand)
        together(leftControl, (kVK_RightCommand, .init(rawValue: CGEventFlags.maskCommand.rawValue | 0x10)), from: 0.5)
        for (key, time) in [(leftControl, 1.0), (leftCommand, 1.5)] {
            keys.turn(key.0, key.1, at: time)
            keys.turn(key.0, at: time + 0.1)
        }
        #expect(keys.signs.isEmpty)
    }

    /// Even when the key that is hidden ends the hiding, by going on to another field.
    @Test func whileMacOSHidesKeysItCouldBeAShortcut() {
        keys.hidesKeys = true
        together(leftControl, leftCommand)
        together(leftControl, leftCommand, from: 0.5) { _ in keys.hidesKeys = false }
        #expect(keys.signs.isEmpty)
        together(leftControl, leftCommand, from: 1)
        #expect(keys.signs == [.again])
    }

    @Test func whileWillowRunsTheyBelongToIt() {
        keys.isWillowRunning = true
        together(leftControl, leftCommand)
        #expect(keys.signs.isEmpty)
    }

    // MARK: What the app does itself

    @Test func itsOwnEventsAreNotThePersons() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(.keyDown, kVK_ANSI_V, .maskCommand, at: 0.1, mark: HandsMark.value)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == plain)
        #expect(keys.watch.sincePress > .seconds(10))
    }

    @Test(arguments: [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown])
    func knowsHowLongAgoThePersonPressedSomething(type: CGEventType) {
        keys.turn(kVK_Function, fn, at: 0)
        #expect(keys.watch.sincePress > .seconds(10))
        keys.send(type, kVK_ANSI_A, at: 1)
        #expect(keys.watch.sincePress < .seconds(10))
    }

    // MARK: Nothing keeps it listening

    @Test func noticesThatTheReleaseGotLost() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.isHeld = false
        keys.watch.look()
        #expect(keys.signs == plain)
    }

    @Test(arguments: [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput])
    func looksAtOnceWhenMacOSHasSwitchedItOff(type: CGEventType) {
        keys.turn(kVK_Function, fn, at: 0)
        keys.send(type, at: nil)
        #expect(keys.signs == [.begin(.dictate)])
        keys.isHeld = false
        keys.send(type, at: nil)
        #expect(keys.signs == plain)
    }

    @Test func aSingleTapEndsWithoutAnotherKey() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Function, at: 0.1)
        keys.watch.look()
        #expect(keys.signs == [.begin(.dictate), .cancel])
    }

    @Test func anEventWithoutATimeHappenedNow() {
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Function, at: nil)
        #expect(keys.signs == plain)
    }

    @Test(arguments: [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification])
    func endsWhenTheMacSleepsOrGoesToAnotherUser(name: Notification.Name) {
        let center = NotificationCenter()
        keys.watch.endOnLeaving(center)
        keys.turn(kVK_Function, fn, at: 0)
        center.post(name: name, object: nil)
        #expect(keys.signs == [.begin(.dictate), .cancel])
    }

    /// Anybody could talk into the app behind it, or have the last text written there.
    @Test func nothingBeginsOnTheLockScreen() {
        keys.isLocked = true
        keys.turn(kVK_Function, fn, at: 0)
        keys.turn(kVK_Function, at: 1)
        together(leftControl, leftCommand, from: 1.1)
        #expect(keys.signs.isEmpty)
    }

    @Test func theDisplayStaysOnWhileSomebodyIsHeard() {
        keys.turn(kVK_Function, at: 0)
        #expect(keys.awake == nil)
        keys.turn(kVK_Function, fn, at: 0.1)
        #expect(keys.awake != nil)
        keys.turn(kVK_Function, at: 1)
        #expect(keys.signs == plain && keys.awake == nil)
    }

    @Test func afterAClickOnTheBarTheKeyBeginsAgain() {
        for (time, flags) in [(0, fn), (0.1, []), (0.2, fn), (0.3, [])] { keys.turn(kVK_Function, flags, at: time) }
        keys.watch.end(.finish)
        keys.turn(kVK_Function, fn, at: 3)
        #expect(keys.signs == [.begin(.dictate), .lock, .finish, .begin(.dictate)])
    }

    // MARK: The setting of macOS

    /// A Mac on which nobody has chosen anything opens the emoji or changes the language.
    @Test(arguments: [(0, false), (1, true), (2, true), (3, true), (nil, true)] as [(Int?, Bool)])
    func knowsWhetherMacOSUsesFnItself(setting: Int?, isUsed: Bool) {
        #expect(KeyWatch.isFnUsed(by: setting) == isUsed)
    }
}
