import AppKit
import AVFoundation
import BigEars
import DictationKit
import ServiceManagement

/// Puts the parts together, and gets everything ready that macOS has to allow first.
@MainActor
final class Dictating {
    let archive = Archive(), learner = Learner()
    private let listener = {
        var parts = Listener.Parts()
        parts.ears = bestEars()
        return Listener(parts: parts)
    }()
    private let bar: Bar, session: Session, watch: KeyWatch
    /// What a click on a line with a button does.
    private var act = {}

    init() {
        let desk = Desk(), bar = Bar(meter: listener.meter), scribe = Scribe(), tidy = Tidy()
        // The session needs the time since the last key, and the keys need the session.
        var watch: KeyWatch?
        func sincePress() -> Duration { watch?.sincePress ?? .zero }
        // Read anew for every dictation, because the person can change the list at any time.
        var names = Words().alikes()
        // Those that stand in the window in which somebody talks.
        var seen = Task { [String]() }
        var last = ""
        let session = Session(parts: .init(
            listener: listener, archive: archive, chime: { [chime = Chime()] in if Chime.isWanted() { chime.play(isBeginning: $0) } }, show: bar.show,
            place: { await desk.place(sincePress: sincePress()) },
            tidied: { text, place in
                names = Words().alikes(onScreen: await seen.value)
                return await tidy.tidied(text, for: PlaceKind(place), names: names, within: .milliseconds(400))
            },
            fitted: { text, place in
                guard case .text(let before, _, let after) = place.field else { return text }
                // How a message ends is a habit of the person, and `tidied` has seen to that.
                let isChat = PlaceKind(place) == .chat
                return Fit.fitted(text, before: before, after: after, isOneLine: place.isOneLine && !isChat, last: isChat ? last : nil) {
                    !names.stand(atTheStartOf: text) && Fit.isKnown($0)
                }
            },
            write: { text, place, isBehindSelection in try await desk.insert(text, at: place, behindSelection: isBehindSelection, sincePress: sincePress()) },
            written: { [learner] in
                last = $0
                learner.watch($0) { await desk.textNow() }
            },
            takesEscape: { watch?.takesEscape = $0 },
            rewrite: { text, place in try await desk.replace(with: text, sincePress: sincePress(), at: place) },
            warmUp: { mode in
                if mode == .scribe { return scribe.warmUp() }
                Task { await tidy.getReady() }
                // Other apps answer when they like, so it is read while the person talks.
                seen = Task.detached {
                    let place = await desk.place()
                    return SoundAlikes.names(in: OpenText.read(place, isChat: PlaceKind(place) == .chat))
                }
            },
            look: { place in await ScribeJob(at: place) },
            scribe: { said, job in try await scribe.run(said, with: job, last: await desk.lastText(sincePress: sincePress())) }))
        // Whoever pastes right behind a dictation wants what they had copied themselves.
        let keys = KeyWatch(onCommand: { Task { await desk.giveBack() } }) { sign in DispatchQueue.main.async { session.take(sign) } }
        (watch, self.watch, self.session, self.bar) = (keys, keys, session, bar)
        session.end = keys.end
        learner.onName = { [weak session] in session?.mention("Learned \($0)", sign: "character.book.closed") }
        bar.onClick = { [weak self] in
            keys.forgetClick()
            if case .notice(_, _, isButton: true) = bar.model.state { self?.act() } else { session.click() }
        }
        // A browser tells about its fields only some time after it was asked, so that happens as soon as it comes to the front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { _ in
            Task { await desk.wake() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] in
            guard ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.willow else { return }
            Task { await self?.closeWillow() }
        }
        Task { await getReady() }
    }

    /// Called for every text that is new in the history.
    var onText: () -> Void {
        get { session.onText }
        set { session.onText = newValue }
    }

    /// Waits until macOS lets the app write in other apps and hear the person. Nobody has to open it again after they have allowed it.
    private func getReady() async {
        // After an update macOS prepares the model for the chip, and that can take half a minute.
        async let model: Void = loadModel()
        var isSettingUp = CommandLine.arguments.contains(App.setsUp), seconds = 0
        func askForEverything() {
            ask(isSettingUp ? Self.whatToPress : "Click to let Downstroke write for you", sign: "hand.raised") {
                isSettingUp = true
                askForEverything()
                // This puts the app into the list. A program can ask only once, and this one needs that later, so a copy does it.
                _ = try? Process.run(Bundle.main.executableURL!, arguments: [App.asks])
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        }
        // With single apps chosen, macOS keeps the keys from us.
        while Reach.now != .everything || !watch.start() {
            askForEverything()
            try? await Task.sleep(for: .seconds(1))
            seconds += 1
            // Should macOS still give the old answer to this copy of the app, a new one takes over.
            if isSettingUp, seconds % 3 == 0, await Self.isANewCopyAllowed(), Reach.now != .everything || !watch.start(), await reopen() { return }
        }
        if isSettingUp {
            bar.show(.notice("Downstroke can write for you now", sign: "checkmark"))
            try? await Task.sleep(for: .seconds(1.5))
        }
        bar.show(.hidden)
        // Asked now, the question does not come in the middle of the first sentence.
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        await closeWillow()
        await model
        guard isSettingUp else { return }
        session.mention("Hold fn and talk, or press it twice", sign: "mic")
        // Its sign can be hidden, because the menu bar is full.
        try? await Task.sleep(for: session.patience + .seconds(1))
        session.mention("Open Downstroke again to see your texts and settings", sign: "list.bullet")
    }

    private static func isANewCopyAllowed() async -> Bool {
        await Task.detached {
            let copy = Process(), pipe = Pipe()
            (copy.executableURL, copy.arguments, copy.standardOutput) = (Bundle.main.executableURL, [App.looks], pipe)
            guard (try? copy.run()) != nil else { return false }
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "\(Reach.everything)"
        }.value
    }

    /// Hands over to a new copy of the app, which leaves the keyboard with System Settings.
    private func reopen() async -> Bool {
        let options = NSWorkspace.OpenConfiguration()
        (options.createsNewApplicationInstance, options.activates, options.arguments) = (true, false, [App.setsUp])
        guard (try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: options)) != nil else { return false }
        NSApp.terminate(nil)
        return true
    }

    /// In the list that is open then. Since macOS 27.3 an app gets there by hand, and macOS offers single apps first.
    private static var whatToPress: String {
        guard #available(macOS 27.3, *) else { return "Switch Downstroke on in this list" }
        return Reach.now == .chosenApps ? "Press ⓘ beside Downstroke, then “Control Your Entire Mac”" : "Press +, choose Downstroke, then “Override System Protections”"
    }

    private static let willow = "com.seewillow.WillowMac"

    /// Both would write the same text. Whoever has closed it once from here wants to have it closed, whenever it opens.
    private func closeWillow() async {
        func willow() -> NSRunningApplication? { .runningApplications(withBundleIdentifier: Self.willow).first }
        if UserDefaults.standard.bool(forKey: "closesWillow") { willow()?.terminate() }
        // For half a minute in which it can be seen.
        var seconds = 0
        while willow() != nil, seconds < 30 {
            switch bar.model.state {
            case .hidden:
                ask("Willow Voice uses fn too. Click to use Downstroke instead", sign: "arrow.left.arrow.right") {
                    UserDefaults.standard.set(true, forKey: "closesWillow")
                    willow()?.terminate()
                    // After a restart neither of them would be there.
                    try? SMAppService.mainApp.register()
                }
            case .notice(_, _, isButton: true): seconds += 1
            default: break
            }
            try? await Task.sleep(for: .seconds(1))
        }
        if case .notice(_, _, isButton: true) = bar.model.state { bar.show(.hidden) }
    }

    private func ask(_ words: String, sign: String, act: @escaping () -> Void) {
        self.act = act
        bar.show(.notice(words, sign: sign, isButton: true))
    }

    /// What goes wrong here comes up again with the first dictation, and then the person hears why.
    private func loadModel() async {
        let slow = Task {
            try await Task.sleep(for: .seconds(2))
            session.isGettingReady = true
        }
        try? await listener.load { [weak self] part in
            Task { @MainActor in self?.showDownload(part) }
        }
        slow.cancel()
        session.isGettingReady = false
    }

    /// Only while the bar has nothing else to say.
    private func showDownload(_ part: Double) {
        let isFree = switch bar.model.state {
        case .hidden, .notice(_, sign: "arrow.down", _): true
        default: false
        }
        if isFree { bar.show(part < 1 ? .notice("Getting the speech model, \(Int(part * 100)) %", sign: "arrow.down") : .hidden) }
    }
}
