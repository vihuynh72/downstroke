import DictationKit
import Foundation

/// From the key to the text at the cursor: it hears while somebody talks, and writes when they are done.
@MainActor
final class Session {
    /// What it works with. Tests bring their own.
    @MainActor struct Parts {
        var listener = Listener()
        var archive = Archive()
        var hush = Hush()
        /// Lets the person hear that it listens now, or that it has stopped.
        var chime: (_ isBeginning: Bool) -> Void = { _ in }
        /// What the bar says.
        var show: (BarModel.State) -> Void
        /// Where the cursor is.
        var place: () async -> Place
        /// What the person meant to write there.
        var tidied: (String, Place) async -> String = { text, _ in text }
        /// The same so that it fits between what stands around the cursor.
        var fitted: (String, Place) -> String = { text, _ in text }
        /// Writes it there, instead of what is selected or behind it. It throws one line for the person when that did not work.
        var write: (String, Place, _ isBehindSelection: Bool) async throws -> Void
        /// It stands there now, and the person can begin to correct it.
        var written: (String) -> Void = { _ in }
        /// Whether Escape is ours and not for the app in front.
        var takesEscape: (Bool) -> Void = { _ in }
        /// Puts a new version in the place of what was selected, or else of the last text.
        var rewrite: (String, Place) async throws -> Void = { _, _ in }
        /// Gets ready what will make a text of it, while the person talks.
        var warmUp: (Mode) -> Void = { _ in }
        /// Reads for Scribe what stands where the person talks, and lets it make a text of what was asked for there.
        var look: (Place) async -> ScribeJob = { _ in ScribeJob(said: "") }
        var scribe: (String, ScribeJob) async throws -> ScribeAnswer = { said, _ in ScribeAnswer(kind: .write, text: said) }
    }

    /// What somebody is saying right now.
    private struct Talk {
        let id = UUID(), start = Date.now
        var mode: Mode
        /// Whether they have let go of the key and go on.
        var isHandsFree = false
        /// Whether the microphone did open, before the next talk began.
        let opening: Task<Bool, Never>
    }

    /// The talk whose beginning could be heard.
    private var chimed: UUID?
    /// Ends the talk for the keys too, when it ends without them.
    var end: (KeySign) -> Void = { _ in }
    /// A new text stands in the history.
    var onText = {}

    /// While macOS prepares the speech model, a text can take a minute. Nobody should think that it is lost.
    var isGettingReady = false { didSet { if !wanted.isEmpty { show() } } }

    /// What is shorter than this, in seconds, was a slip and is not worth keeping.
    var shortest = 2.0
    /// After that many seconds nobody wants to believe that it is lost.
    var long = 10.0
    /// A press that ends sooner can be a shortcut, such as Fn with an arrow. Nobody loses their music or an answer because of that.
    var shortcut = Duration.milliseconds(300)
    /// How long the person gets to read a line.
    var patience = Duration.seconds(4)

    private let parts: Parts
    private var talk: Talk?
    /// The texts that are still on their way, one after the other.
    private var work: Task<Void, Never>?
    /// Those that somebody still wants to have, and whether Scribe makes them.
    private var wanted: [UUID: Mode] = [:]
    /// Scribe at work.
    private var scribing: Task<ScribeAnswer, Error>?
    /// What the bar says to the person and for how long, and what takes it away after that.
    private var said: (state: BarModel.State, time: Duration)?, saying: Task<Void, Never>?

    init(parts: Parts) { self.parts = parts }

    func take(_ sign: KeySign) {
        switch sign {
        case .begin(let mode): begin(mode)
        case .change(let mode):
            talk?.mode = mode
            parts.warmUp(mode)
        case .lock: talk?.isHandsFree = true
        case .finish: finish()
        case .cancel: cancel()
        case .again: again()
        }
        show()
    }

    /// A click on the bar: whoever talks is done, and whoever reads has read it.
    func click() {
        if talk != nil { return end(.finish) }
        beSilent()
        show()
    }

    private func begin(_ mode: Mode) {
        parts.warmUp(mode)
        let listener = parts.listener
        let talk = Talk(mode: mode, opening: Task {
            do {
                return try await listener.begin { line in Task { @MainActor [weak self] in self?.stop(.finish, line) } }
            } catch {
                stop(.cancel, error.localizedDescription)
                return false
            }
        })
        self.talk = talk
        Task {
            // The sound says that somebody is heard from now on, and it comes before the loudspeakers are muted. A headset can need
            // two seconds.
            let pause = shortcut * 2 / 5
            try? await Task.sleep(for: pause)
            guard await talk.opening.value, self.talk?.id == talk.id else { return }
            parts.chime(true)
            chimed = talk.id
            try? await Task.sleep(for: shortcut - pause)
            guard self.talk?.id == talk.id else { return }
            beSilent()
            parts.hush.begin()
        }
    }

    /// The microphone did not open, or went away. What was heard until then is written all the same.
    private func stop(_ sign: KeySign, _ line: String) {
        // Somebody can have let go already, and waits for a text. A shortcut waits for nothing.
        if talk != nil { end(sign) } else if wanted.isEmpty { return }
        tell(line, sign: "mic.slash")
    }

    private func finish() {
        guard let talk else { return }
        self.talk = nil
        wanted[talk.id] = talk.mode
        // The person can turn to another window while the last words are read.
        let place = Task { await parts.place() }, earlier = work
        let job = talk.mode == .scribe ? Task { await parts.look(place.value) } : nil
        work = Task {
            let heard = await hear(talk)
            await earlier?.value
            await write(heard, of: talk, at: place.value, job)
            wanted[talk.id] = nil
            show()
        }
    }

    /// Throws away what is being said, or else stops the texts that are still on their way and takes an answer away. A longer one goes
    /// into the history all the same, for Escape can be a slip too.
    private func cancel() {
        guard let talk else {
            wanted = [:]
            scribing?.cancel()
            return beSilent()
        }
        self.talk = nil
        let seconds = Date.now.timeIntervalSince(talk.start)
        Task {
            if seconds > shortest {
                await write(hear(talk), of: talk, at: parts.place())
                if seconds > long { mention("Not written. You find it in your texts", sign: "tray") }
                return
            }
            _ = await talk.opening.value
            guard self.talk == nil else { return }
            await parts.listener.drop()
            parts.hush.end()
        }
    }

    /// Writes the last text once more.
    private func again() {
        guard talk == nil, wanted.isEmpty else { return }
        Task {
            guard let last = await parts.archive.recent(1).first?.text, !last.isEmpty else { return }
            let place = await parts.place()
            do { try await parts.write(parts.fitted(last, place), place, false) } catch { tell(error) }
        }
    }

    private func hear(_ talk: Talk) async -> Heard {
        let heard = await talk.opening.value ? await parts.listener.finish { [weak self] in await self?.hasClosed(talk) } : Heard()
        if self.talk == nil { parts.hush.end() }
        return heard
    }

    /// The microphone is closed, so nothing of this is heard. Somebody can have begun to talk again meanwhile.
    private func hasClosed(_ talk: Talk) {
        guard self.talk == nil else { return }
        parts.hush.end()
        if chimed == talk.id { parts.chime(false) }
    }

    private func write(_ heard: Heard, of talk: Talk, at place: Place, _ job: Task<ScribeJob, Never>? = nil) async {
        if let problem = heard.problem { tell(problem, sign: "exclamationmark") }
        // Sound that could not be read is kept too, when it is more than a slip.
        guard !heard.text.isEmpty || heard.problem != nil && heard.seconds > shortest else { return }
        // First of all it is kept, whatever comes after.
        do {
            try await parts.archive.keep(Dictation(id: talk.id, date: talk.start, seconds: heard.seconds, heard: heard.text, text: heard.text,
                                                   app: place.app, bundle: place.bundle, isScribe: talk.mode == .scribe),
                                         sound: heard.sound)
        } catch {
            tell("Your text could not be saved: \(error.localizedDescription)", sign: "externaldrive.badge.xmark")
        }
        defer { onText() }
        // What was thrown away stays as it was said.
        guard !heard.text.isEmpty, wanted[talk.id] != nil else { return }
        do {
            if let job { try await scribe(heard.text, of: talk, at: place, job.value) } else { try await dictate(heard.text, of: talk, at: place) }
        } catch is CancellationError {
        } catch { tell(error) }
    }

    private func dictate(_ said: String, of talk: Talk, at place: Place) async throws {
        let text = await parts.tidied(said, place)
        if text != said { try? await parts.archive.change(talk.id, text: text) }
        guard wanted[talk.id] != nil else { return }
        // By now the text before this one has arrived, and this one has to fit behind it.
        try await parts.write(parts.fitted(text, parts.place()), place, false)
        parts.written(text)
    }

    private func scribe(_ said: String, of talk: Talk, at place: Place, _ job: ScribeJob) async throws {
        let work = Task { try await parts.scribe(said, job) }
        scribing = work
        defer { scribing = nil }
        let answer = try await work.value
        try? await parts.archive.change(talk.id, text: answer.text)
        guard wanted[talk.id] != nil else { return }
        switch answer.kind {
        case .answer: tell(.answer(answer.text), for: .seconds(4) + .milliseconds(400) * answer.text.split(separator: " ").count)
        case .replace: try await parts.rewrite(answer.text, place)
        case .write:
            // Something new does not take the place of what the person has selected.
            let here = await parts.place()
            try await parts.write(parts.fitted(answer.text, here.behindSelection), place, !here.selection.isEmpty)
        }
        if let trouble = answer.trouble { tell(trouble, sign: "exclamationmark") }
    }

    /// Something good to know, while the bar has nothing else to say.
    func mention(_ line: String, sign: String) { if talk == nil, wanted.isEmpty, said == nil { tell(line, sign: sign) } }

    /// A text that could not be written is on the clipboard.
    private func tell(_ error: Error) { tell(error.localizedDescription, sign: error is DeskError ? "doc.on.clipboard" : "exclamationmark") }

    private func tell(_ line: String, sign: String) { tell(.notice(line, sign: sign), for: patience) }

    /// Says something in the bar for a while.
    private func tell(_ state: BarModel.State, for time: Duration) {
        beSilent()
        said = (state, time)
        show()
    }

    /// Escape is for the one who talks, waits for a text or reads an answer.
    private var needsEscape: Bool {
        if case .answer = said?.state { true } else { talk != nil || !wanted.isEmpty }
    }

    private func beSilent() {
        saying?.cancel()
        (said, saying) = (nil, nil)
    }

    private func show() {
        parts.takesEscape(needsEscape)
        // Whoever talks sees that they are heard. What came meanwhile waits for them, and its time begins when it can be read.
        if let talk { return parts.show(.listening(isScribe: talk.mode == .scribe, since: talk.isHandsFree ? talk.start : nil)) }
        if let said {
            parts.show(said.state)
            saying = saying ?? Task {
                try? await Task.sleep(for: said.time)
                guard !Task.isCancelled else { return }
                beSilent()
                show()
            }
        } else if wanted.isEmpty {
            parts.show(.hidden)
        } else {
            parts.show(isGettingReady ? .notice("Getting the speech model ready. Your words are kept", sign: "hourglass") : .working(isScribe: wanted.values.contains(.scribe)))
        }
    }
}

private extension Place {
    /// As if the cursor stood behind what is selected.
    var behindSelection: Place {
        guard case .text(let before, let selection, let after) = field, !selection.isEmpty else { return self }
        var place = self
        place.field = .text(before: (before ?? "") + selection, selection: "", after: after)
        return place
    }
}
