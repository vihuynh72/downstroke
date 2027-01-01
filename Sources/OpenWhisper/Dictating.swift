import AppKit
import AVFoundation
import DictationKit

/// Puts the parts together, and gets everything ready that macOS has to allow first.
@MainActor
final class Dictating {
    let archive = Archive(), learner = Learner()
    private let listener = Listener(), bar: Bar, session: Session, watch: KeyWatch
    /// What a click on a line with a button does.
    private var act = {}

    init() {
        let desk = Desk(), bar = Bar(meter: listener.meter), scribe = Scribe()
        // The session needs the time since the last key, and the keys need the session.
        var watch: KeyWatch?
        func sincePress() -> Duration { watch?.sincePress ?? .zero }
        // Read anew for every dictation, because the person can change the list at any time.
        var names = Words().alikes()
        let session = Session(parts: .init(
            listener: listener, archive: archive, show: bar.show,
            place: { await desk.place(sincePress: sincePress()) },
            tidied: { text, _ in
                names = Words().alikes()
                // A long text takes a moment.
                return await Task.detached { [names] in names.corrected(text) }.value
            },
            fitted: { text, place in
                guard case .text(let before, _, let after) = place.field else { return text }
                return Fit.fitted(text, before: before, after: after) { !names.stand(atTheStartOf: text) && Fit.isKnown($0) }
            },
            write: { text, place, isBehindSelection in try await desk.insert(text, at: place, behindSelection: isBehindSelection) },
            written: { [learner] in learner.watch($0) { await desk.textNow() } },
            takesEscape: { watch?.takesEscape = $0 },
            rewrite: { text, place in try await desk.replaceLast(with: text, sincePress: sincePress(), at: place) },
            warmUp: scribe.warmUp,
            scribe: { said, place in
                let last = await desk.lastText(sincePress: sincePress())
                return try await scribe.run(ScribeJob(said, at: place, last: last.map { $0.age < .seconds(300) ? $0.text : "" } ?? ""))
            }))
        let keys = KeyWatch { sign in DispatchQueue.main.async { session.take(sign) } }
        (watch, self.watch, self.session, self.bar) = (keys, keys, session, bar)
        session.end = keys.end
        learner.onName = { [weak session] in session?.mention("Learned \($0)", sign: "character.book.closed") }
        bar.onClick = { [weak self] in
            if case .notice(_, _, isButton: true) = bar.model.state { self?.act() } else { session.click() }
        }
        // A browser tells about its fields only some time after the first question, so it is asked as soon as it comes to the front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { _ in
            Task { await desk.place() }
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
        var isSettingUp = false
        while Reach.now == .nothing || !watch.start() {
            ask(isSettingUp ? Self.whatToPress : "Click to let openwhisper write for you", sign: "hand.raised") {
                isSettingUp = true
                // This puts the app into the list, where it then only has to be switched on.
                CGRequestPostEventAccess()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
            try? await Task.sleep(for: .seconds(1))
        }
        if isSettingUp {
            bar.show(.notice("openwhisper can write for you now", sign: "checkmark"))
            try? await Task.sleep(for: .seconds(1.5))
        }
        bar.show(.hidden)
        // Asked now, the question does not come in the middle of the first sentence.
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        await model
        await closeWillow()
        if isSettingUp { session.mention("Hold fn and talk, or press it twice", sign: "mic") }
    }

    /// In the list that is open then. Since macOS 27.3 an app gets there by hand.
    private static let whatToPress = if #available(macOS 27.3, *) { "Press +, choose openwhisper, then “Override System Protections”" } else { "Switch openwhisper on in this list" }

    /// Both would write the same text. Whoever has closed it once from here wants to have it closed.
    private func closeWillow() async {
        func willow() -> NSRunningApplication? { .runningApplications(withBundleIdentifier: "com.seewillow.WillowMac").first }
        if UserDefaults.standard.bool(forKey: "closesWillow") { willow()?.terminate() }
        for _ in 0..<30 where willow() != nil {
            if case .hidden = bar.model.state {
                ask("Willow Voice uses Fn too. Click to close it", sign: "xmark.circle") {
                    UserDefaults.standard.set(true, forKey: "closesWillow")
                    willow()?.terminate()
                }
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
        try? await listener.load { [weak self] part in
            Task { @MainActor in self?.showDownload(part) }
        }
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
