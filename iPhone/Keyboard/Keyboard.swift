import AVFoundation
import SwiftUI
import UIKit

/// The keyboard: one tap to talk, one when you are done, and the text stands at the cursor. What was heard wrong can be put right with the
/// same keyboard.
///
/// It can listen in two ways. By itself, and then nobody leaves the app they are in, but iOS ends that when they do. Or through the app
/// `Recorder`, which goes on in every other app until they say that they are done, and there the first time takes a look at the app.
final class Keyboard: UIInputViewController {
    private let model = KeyboardModel()
    private lazy var microphone = WebMicrophone { [weak self] in self?.take($0) }
    private let speech = Speech()
    /// Their names, which the Mac puts in when it builds the app.
    private let bundled = Words(file: Bundle.main.url(forResource: "words", withExtension: "txt") ?? URL(filePath: "/dev/null"))
    /// What this keyboard has learned itself, in Application Support of its own container.
    private let learned = Words()
    private lazy var known = HandFix.names(in: [learned, bundled])
    private var fix = HandFix(), pause: Task<Void, Never>?
    private var people: [String] = [], isAttached = false
    private let dictionary = UITextChecker()
    /// What is never a slip: their names, and the short forms that they have given to iOS.
    private var own: [String: String] = [:]
    /// The letters of the word that is being typed, and what was put right last. What was dictated is not touched.
    private var typed = "", repaired: (from: String, to: String)?, wanted: Set<String> = []
    private let tap = UIImpactFeedbackGenerator(style: .soft)
    /// What was written last, so that it can be taken back.
    private var last = ""
    /// What the app is writing down for this keyboard, and whether somebody has said that it is done.
    private var talk: UUID?, isDone = false, isVisible = false, hasAnswered = false
    private var lastSpace = ContinuousClock.now, lastShift = ContinuousClock.now, isCancelled = false

    /// The view of a keyboard that may click.
    private final class Base: UIInputView, UIInputViewAudioFeedback { var enableInputClicksWhenVisible: Bool { true } }

    override func loadView() { view = Base(frame: .zero, inputViewStyle: .keyboard) }

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: KeyboardView(model: model))
        addChild(host)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        let height = view.heightAnchor.constraint(equalToConstant: KeyboardView.height)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height, host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        model.onAct = { [weak self] in self?.act($0) }
        model.onTalk = { [weak self] in self?.pressTalk() }
        model.onDone = { [weak self] in self?.writeKept() }
        model.onCancel = { [weak self] in self?.cancel() }
        model.onUndo = { [weak self] in self?.undo() }
        Line.hear(.said) { [weak self] _ in self?.follow() }
        Line.hear(.pong) { [weak self] _ in self?.hasAnswered = true }
        Line.hear(.level) { [weak self] in if self?.talk != nil { self?.model.hear(Float($0) / 9_000) } }
        // iOS knows how the people in their contacts are written.
        requestSupplementaryLexicon { [weak self] lexicon in
            let entries = lexicon.entries.map { ($0.userInput, $0.documentText) }
            Task { @MainActor in
                self?.people = entries.map(\.1)
                self?.own.merge(entries.map { ($0.0.lowercased(), $0.1) }) { mine, _ in mine }
            }
        }
        own = byTyping(known.all)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.showsGlobe = needsInputModeSwitchKey
        model.state = .idle
        let kind = textDocumentProxy.keyboardType
        (model.page, model.extra) = (kind == .numbersAndPunctuation ? .numbers : .letters, kind == .emailAddress ? ["@", "."] : kind == .URL ? ["/", "."] : [])
        // Without full access there is no microphone. It can have been switched on since the last time.
        if hasFullAccess, !isAttached {
            isAttached = true
            microphone.attach(to: view)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        guard !catchUp(), model.startsAtOnce else { return }
        Task {
            // Nobody wants to be taken to another app only because a keyboard has opened.
            if Line.settings.staysOn, await isAppThere() { beginInApp() } else { beginHere() }
        }
    }

    /// The app in front goes away, and with it the place for the text. What the app writes down goes on, and what was heard here is kept.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        goOn()
        (fix, pause) = (HandFix(), nil)
        guard talk == nil, model.state.isListening else { return }
        let id = UUID()
        // At once, because iOS stops a keyboard soon after this.
        if !speech.words.isEmpty { Line.tell(Line.Said(id: id, phase: .kept, words: speech.words), at: .said) }
        isCancelled = true
        microphone.stop()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        look()
        if around.isEmpty { show(fix.emptied(known, into: learned)) }
    }

    /// Sees what stands before the cursor: whether a sentence begins, and whether the last text can still be taken back.
    private func look() {
        let proxy = textDocumentProxy, before = proxy.documentContextBeforeInput
        // Some apps want a dark keyboard, whatever the iPhone is set to.
        overrideUserInterfaceStyle = proxy.keyboardAppearance == .dark ? .dark : .unspecified
        model.canUndo = !last.isEmpty && before?.hasSuffix(last) == true
        model.enter = switch proxy.returnKeyType { case .send: "paperplane"; case .search, .google: "magnifyingglass"; case .go, .next, .continue: "arrow.right"; default: "return" }
        guard model.shift != .locked else { return }
        let isCapital = switch proxy.autocapitalizationType ?? .sentences {
        case .none: false
        case .allCharacters: true
        case .words: before?.last?.isWhitespace ?? true
        default: Typing.beginsASentence(after: before)
        }
        model.shift = isCapital ? .once : .off
    }

    // MARK: - Typing

    private func act(_ act: KeysView.Act) {
        let proxy = textDocumentProxy
        defer { if act != .press(.shift) { spell(act) } }
        switch act {
        case .press(.text(let text)):
            if ".,?!;:)".contains(text) { repair(before: text) }
            proxy.insertText(text)
            // A sign is mostly the only one, and letters follow.
            if text == "'" { model.page = .letters }
        case .press(.space):
            let isFullStop = .now < lastSpace + .milliseconds(700) && Typing.isFullStop(after: proxy.documentContextBeforeInput)
            if isFullStop { proxy.deleteBackward() } else { repair(before: " ") }
            proxy.insertText(isFullStop ? ". " : " ")
            (lastSpace, model.page) = (.now, .letters)
        case .press(.enter):
            repair(before: "\n")
            // It may be sent with this, and then the field is empty.
            notice()
            proxy.insertText("\n")
            model.page = .letters
            return look()
        case .press(.delete): if !takeBack() { proxy.deleteBackward() }
        case .deleteWord: for _ in 0..<Typing.lengthOfTheLastWord(in: proxy.documentContextBeforeInput) { proxy.deleteBackward() }
        case .moveCursor(let steps): return proxy.adjustTextPosition(byCharacterOffset: steps)
        case .press(.page(let page)): return model.page = page
        case .press(.globe): return advanceToNextInputMode()
        case .press(.shift):
            // Twice means capitals until the next tap.
            model.shift = model.shift == .locked ? .off : .now < lastShift + .milliseconds(350) ? .locked : model.shift == .off ? .once : .off
            return lastShift = .now
        }
        notice()
        look()
    }

    /// Keeps the letters of the word at the cursor.
    private func spell(_ act: KeysView.Act) {
        switch act {
        case .press(.text(let text)) where text.allSatisfy { $0.isLetter || $0 == "'" }: typed += text
        case .press(.delete): typed = String(typed.dropLast())
        case .press(.page): break
        default: typed = ""
        }
        // The next word has begun.
        if !typed.isEmpty, act != .press(.delete) { repaired = nil }
    }

    /// Puts a slip right as soon as the word is over.
    private func repair(before end: String) {
        let proxy = textDocumentProxy, word = typed
        repaired = nil
        guard !word.isEmpty, !wanted.contains(word), proxy.autocorrectionType != .no, ![.URL, .emailAddress, .webSearch].contains(proxy.keyboardType ?? .default),
              proxy.documentContextBeforeInput?.hasSuffix(word) == true, proxy.documentContextAfterInput?.first?.isLetter != true else { return }
        let all = NSRange(location: 0, length: word.utf16.count)
        let isKnown = dictionary.rangeOfMisspelledWord(in: word, range: all, startingAt: 0, wrap: false, language: "en_US").location == NSNotFound
        guard let meant = Repair.meant(by: word, isKnown: isKnown, own: own, guesses: { dictionary.guesses(forWordRange: all, in: word, language: "en_US") ?? [] }) else { return }
        for _ in word { proxy.deleteBackward() }
        proxy.insertText(meant)
        repaired = (word, meant + end)
    }

    /// Delete right after that means that it was no slip. Then it stays as it was typed.
    private func takeBack() -> Bool {
        guard let (from, to) = repaired, textDocumentProxy.documentContextBeforeInput?.hasSuffix(to) == true else { return false }
        repaired = nil
        for _ in to { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(from)
        wanted.insert(from)
        // The delete key takes one letter off below.
        typed = from + " "
        return true
    }

    private func undo() {
        guard model.canUndo else { return }
        for _ in last { textDocumentProxy.deleteBackward() }
        (last, fix) = ("", HandFix())
        look()
    }

    // MARK: - Learning

    private var around: String { (textDocumentProxy.documentContextBeforeInput ?? "") + (textDocumentProxy.documentContextAfterInput ?? "") }

    /// After a change with these keys. A while without another one means that somebody is done, and a longer one right behind a letter,
    /// where a name may only be half typed.
    private func notice() {
        fix.changed(to: around)
        pause?.cancel()
        let isInAWord = textDocumentProxy.documentContextBeforeInput?.last?.isLetter == true
        pause = Task {
            try? await Task.sleep(for: .seconds(isInAWord ? 10 : 3))
            if !Task.isCancelled { goOn() }
        }
    }

    private func goOn() {
        pause?.cancel()
        show(fix.goOn(known, into: learned))
    }

    /// Takes over what was just learned, and says for a moment which names are new.
    private func show(_ new: [String]?) {
        guard let new else { return }
        known = HandFix.names(in: [learned, bundled])
        guard !new.isEmpty else { return }
        own.merge(byTyping(new)) { _, new in new }
        let message = "Learned \(new.joined(separator: ", "))"
        model.learned = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if model.learned == message { model.learned = nil }
        }
    }

    private func byTyping(_ names: [String]) -> [String: String] {
        Dictionary(names.filter { !$0.contains(" ") }.map { ($0.lowercased(), $0) }) { first, _ in first }
    }

    // MARK: - Talking

    private func pressTalk() {
        if model.state.isListening { return end() }
        guard model.state != .working else { return }
        guard hasFullAccess else { return model.state = .trouble("Switch on “Allow Full Access” for Downstroke in Settings, Keyboards") }
        goOn()
        // After a pause it goes on with what was said before.
        let before = model.state == .kept ? model.words : ""
        Line.settings.staysOn ? beginInApp(after: before) : beginHere(after: before)
    }

    private func beginHere(after before: String = "") {
        guard hasFullAccess else { return }
        guard AVAudioApplication.shared.recordPermission == .granted else { return model.state = .trouble("Open Downstroke once and allow the microphone") }
        if let problem = speech.problem { return model.state = .trouble(problem) }
        Line.clear(.said)
        tap.prepare()
        (talk, isCancelled, model.words) = (nil, false, before)
        model.state = .opening
        speech.begin(names: known.all + people, after: before) { [weak self] in self?.model.words = $0 }
        microphone.start()
    }

    private func beginInApp(after before: String = "") {
        let id = UUID()
        (talk, isDone, model.words) = (id, false, before)
        model.state = .opening
        Line.clear(.said)
        Line.tell(Line.Ask(id: id, what: .begin, names: Array((known.all + people).prefix(100)), before: before), at: .ask)
        Task {
            if await isAppThere() { return }
            // It begins as soon as it is in front, and goes on when they are back.
            guard await !AppLauncher.open(from: self), talk == id else { return }
            (talk, model.state) = (nil, .trouble("Open Downstroke, tap Talk there, and come back"))
        }
    }

    /// Whether the app runs and would hear somebody.
    private func isAppThere() async -> Bool {
        hasAnswered = false
        Line.call(.ping)
        for _ in 0..<30 where !hasAnswered { try? await Task.sleep(for: .milliseconds(10)) }
        return hasAnswered
    }

    /// Somebody comes back, perhaps in another app, while the app listens or has something for them.
    private func catchUp() -> Bool {
        guard let said = Line.last(Line.Said.self, at: .said), said.at > .now - 12 * 3_600 else { return false }
        talk = said.id
        // Done was pressed somewhere else, so the text belongs here.
        isDone = said.phase == .working || said.phase == .done
        // After a while nobody expects it any more, so it is offered and not written.
        if said.phase == .done, said.at < .now - 120 { keep(said) } else { follow() }
        if said.phase == .listening || said.phase == .working {
            Task {
                // iOS may have ended the app. Then the words until there are all there is.
                if await !isAppThere(), talk == said.id, isVisible { keep(said) }
            }
        }
        return true
    }

    /// Shows how far the app is.
    private func follow() {
        guard isVisible, let talk else { return }
        guard let said = Line.last(Line.Said.self, at: .said), said.id == talk else { return }
        model.words = said.words
        switch said.phase {
        case .listening:
            if model.state == .opening { tap.impactOccurred() }
            model.state = .listening
        case .working: model.state = .working
        case .kept: keep(said)
        case .done where isDone:
            finish(said.words)
        case .done: break
        }
    }

    /// Offers the words. Without any there is nothing to go on with.
    private func keep(_ said: Line.Said) {
        guard said.words.isEmpty else { return (model.words, model.state) = (said.words, .kept) }
        Line.clear(.said)
        (talk, model.state) = (nil, said.why.isEmpty ? .idle : .trouble(said.why))
    }

    private func finish(_ heard: String) {
        Line.clear(.said)
        talk = nil
        write(heard)
        model.state = heard.isEmpty ? .trouble("I did not hear any words") : .idle
    }

    private func end() {
        guard model.state.isListening else { return }
        guard let id = talk else { return microphone.stop() }
        (isDone, model.state) = (true, .working)
        tap.impactOccurred()
        Line.tell(Line.Ask(id: id, what: .done), at: .ask)
        let words = model.words
        Task {
            try? await Task.sleep(for: .seconds(5))
            // The app is gone. What it has said last is still here.
            if talk == id, isVisible, model.state == .working { finish(words) }
        }
    }

    private func writeKept() {
        if let talk { Line.tell(Line.Ask(id: talk, what: .cancel), at: .ask) }
        finish(model.words)
    }

    private func cancel() {
        isCancelled = true
        if let id = talk {
            Line.tell(Line.Ask(id: id, what: .cancel), at: .ask)
            Line.clear(.said)
            return (talk, model.state, model.words) = (nil, .idle, "")
        }
        if model.state.isListening { return microphone.stop() }
        (model.state, model.words) = (.idle, "")
    }

    private func take(_ event: WebMicrophone.Event) {
        switch event {
        case .started:
            model.state = .listening
            tap.impactOccurred()
        case .sound(let sound, let level):
            speech.hear(sound)
            model.hear(level)
        case .ended(let why):
            tap.impactOccurred()
            model.state = .working
            Task {
                let heard = await speech.finish()
                guard !isCancelled else { return (model.state, model.words) = (.idle, "") }
                write(heard)
                // What was understood until then is written all the same.
                model.state = why.map { .trouble($0) } ?? (heard.isEmpty ? .trouble("I did not hear any words") : .idle)
            }
        }
    }

    private func write(_ heard: String) {
        model.words = ""
        guard !heard.isEmpty else { return }
        let proxy = textDocumentProxy, names = known.alikes
        var text = PhoneTidy.tidied(heard, names: names)
        // A message of one sentence has no full stop.
        if proxy.returnKeyType == .send, text.hasSuffix("."), !text.dropLast().contains(where: { ".?!".contains($0) }) { text.removeLast() }
        text = Fit.fitted(text, before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput, last: last) {
            !names.stand(atTheStartOf: text) && Fit.isKnown($0)
        }
        proxy.insertText(text)
        (last, typed) = (text, "")
        fix.wrote(text)
        look()
    }
}

/// The same clean-up as on the Mac, without the part that needs the language model of macOS.
enum PhoneTidy {
    static func tidied(_ heard: String, names: SoundAlikes) -> String {
        Breaks.split(names.corrected(heard)).map { part in
            SpokenCorrections.pieces(of: Stumbles.removed(from: Fillers.removed(from: part.text))).map { piece in
                guard piece.mayBeWrong, let plain = PlainCorrections.carriedOut(piece.text.trimmingCharacters(in: .whitespaces)) else { return piece.text }
                return plain + piece.text.reversed().prefix(while: \.isWhitespace).reversed()
            }.joined() + part.end
        }.joined()
    }
}
