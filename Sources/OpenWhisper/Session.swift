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
        /// What the bar says.
        var show: (BarModel.State) -> Void
        /// Where the cursor is.
        var place: () async -> Place
        /// What the person meant to write there.
        var tidied: (String, Place) async -> String = { text, _ in text }
        /// Writes it there. It throws one line for the person when that did not work.
        var write: (String, Place) async throws -> Void
    }

    /// What somebody is saying right now.
    private struct Talk {
        let id = UUID(), start = Date.now
        var mode: Mode
        /// Whether they have let go of the key and go on.
        var isHandsFree = false
        /// Whether the microphone did open.
        let opening: Task<Bool, Never>
    }

    /// Ends the talk for the keys too, when it ends without them.
    var end: (KeySign) -> Void = { _ in }
    /// A new text stands in the history.
    var onText = {}

    /// What is shorter than this, in seconds, was a slip and is not worth keeping.
    var shortest = 2.0
    /// How long the person gets to read a line.
    var patience = Duration.seconds(4)

    private let parts: Parts
    private var talk: Talk?
    /// The texts that are still on their way, one after the other.
    private var work: Task<Void, Never>?
    /// Those that somebody still wants to have written.
    private var wanted: Set<UUID> = []
    private var notice: Task<Void, Never>?

    init(parts: Parts) { self.parts = parts }

    func take(_ sign: KeySign) {
        switch sign {
        case .begin(let mode): begin(mode)
        case .change(let mode): talk?.mode = mode
        case .lock: talk?.isHandsFree = true
        case .finish: finish()
        case .cancel: cancel()
        case .again: break
        }
        show()
    }

    private func begin(_ mode: Mode) {
        // Nobody reads on while they talk.
        notice?.cancel()
        notice = nil
        parts.hush.begin()
        let listener = parts.listener
        talk = Talk(mode: mode, opening: Task {
            do {
                try await listener.begin { line in Task { @MainActor [weak self] in self?.stop(.finish, line) } }
                return true
            } catch {
                stop(.cancel, error.localizedDescription)
                return false
            }
        })
    }

    /// The microphone did not open, or went away. What was heard until then is written all the same.
    private func stop(_ sign: KeySign, _ line: String) {
        guard talk != nil else { return }
        end(sign)
        tell(line, sign: "mic.slash")
    }

    private func finish() {
        guard let talk else { return }
        self.talk = nil
        wanted.insert(talk.id)
        // The person can turn to another window while the last words are read.
        let place = Task { await parts.place() }, earlier = work
        work = Task {
            let heard = await hear(talk)
            await earlier?.value
            await write(heard, of: talk, at: place.value)
            wanted.remove(talk.id)
            show()
        }
    }

    /// Throws away what is being said, or else stops the texts that are still on their way. A longer one goes into the history all
    /// the same, for Escape can be a slip too.
    private func cancel() {
        guard let talk else { return wanted = [] }
        self.talk = nil
        Task {
            if Date.now.timeIntervalSince(talk.start) > shortest { return await write(hear(talk), of: talk, at: parts.place()) }
            _ = await talk.opening.value
            guard self.talk == nil else { return }
            await parts.listener.drop()
            parts.hush.end()
        }
    }

    private func hear(_ talk: Talk) async -> Heard {
        let heard = await talk.opening.value ? await parts.listener.finish() : Heard()
        // Somebody can have begun to talk again meanwhile.
        if self.talk == nil { parts.hush.end() }
        return heard
    }

    private func write(_ heard: Heard, of talk: Talk, at place: Place) async {
        if let problem = heard.problem { tell(problem, sign: "exclamationmark") }
        // Sound that could not be read is kept too, when it is more than a slip.
        guard !heard.text.isEmpty || heard.problem != nil && heard.seconds > shortest else { return }
        // First of all it is kept, whatever comes after.
        do {
            try await parts.archive.keep(Dictation(id: talk.id, date: talk.start, seconds: heard.seconds, heard: heard.text, text: heard.text,
                                                   app: place.app, bundle: place.bundle, window: place.window), sound: heard.sound)
        } catch {
            tell("Your text could not be saved: \(error.localizedDescription)", sign: "externaldrive.badge.xmark")
        }
        defer { onText() }
        guard !heard.text.isEmpty else { return }
        // By now the text before this one has arrived, and this one has to fit behind it.
        let text = await parts.tidied(heard.text, parts.place())
        if text != heard.text { try? await parts.archive.change(talk.id, text: text) }
        guard wanted.contains(talk.id) else { return }
        do { try await parts.write(text, place) } catch { tell(error.localizedDescription, sign: "doc.on.clipboard") }
    }

    /// One line in the bar for a few seconds. Whoever talks meanwhile sees that they are heard.
    private func tell(_ line: String, sign: String) {
        notice?.cancel()
        parts.show(.notice(line, sign: sign))
        notice = Task {
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            notice = nil
            show()
        }
    }

    private func show() {
        if let talk { return parts.show(.listening(isScribe: talk.mode == .scribe, since: talk.isHandsFree ? talk.start : nil)) }
        guard notice == nil else { return }
        parts.show(wanted.isEmpty ? .hidden : .working(isScribe: false))
    }
}
