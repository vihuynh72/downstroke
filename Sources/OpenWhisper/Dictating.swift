import AppKit
import AVFoundation
import DictationKit

/// Puts the parts together, and gets everything ready that macOS has to allow first.
@MainActor
final class Dictating {
    let archive = Archive()
    private let listener = Listener(), bar: Bar, session: Session, watch: KeyWatch

    init() {
        let desk = Desk(), bar = Bar(meter: listener.meter)
        // The session needs the time since the last key, and the keys need the session.
        var watch: KeyWatch?
        let session = Session(parts: .init(
            listener: listener, archive: archive, show: bar.show,
            place: { await desk.place(sincePress: watch?.sincePress ?? .zero) },
            tidied: { text, place in
                guard case .text(let before, _, let after) = place.field else { return text }
                return Fit.fitted(text, before: before, after: after)
            },
            write: { text, place in try await desk.insert(text, at: place) }))
        let keys = KeyWatch { sign in DispatchQueue.main.async { session.take(sign) } }
        session.end = keys.end
        // A browser tells about its fields only some time after the first question, so it is asked as soon as it comes to the front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { _ in
            Task { await desk.place() }
        }
        (watch, self.watch, self.session, self.bar) = (keys, keys, session, bar)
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
        bar.onClick = {
            // This puts the app into the list, where it then only has to be switched on.
            CGRequestPostEventAccess()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        let question = BarModel.State.notice("Click to let openwhisper write for you", sign: "hand.raised", isButton: true)
        while Reach.now == .nothing || !watch.start() {
            bar.show(question)
            try? await Task.sleep(for: .seconds(1))
        }
        if bar.model.state == question { bar.show(.hidden) }
        bar.onClick = { [watch] in watch.end(.finish) }
        // Asked now, the question does not come in the middle of the first sentence.
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        await model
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
