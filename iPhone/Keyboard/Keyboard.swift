import AVFoundation
import SwiftUI
import UIKit

/// The keyboard: one tap to talk, one when you are done, and the text stands at the cursor. Nobody leaves the app they are in, and what
/// was heard wrong can be put right with the same keyboard.
final class Keyboard: UIInputViewController {
    private let model = KeyboardModel()
    private lazy var microphone = WebMicrophone { [weak self] in self?.take($0) }
    private let speech = Speech()
    /// Their names, which the Mac puts in when it builds the app.
    private let words = Words(file: Bundle.main.url(forResource: "words", withExtension: "txt") ?? URL(filePath: "/dev/null"))
    private lazy var names = words.alikes()
    private var people: [String] = [], isAttached = false
    private let tap = UIImpactFeedbackGenerator(style: .soft)
    /// What was written last, so that it can be taken back.
    private var last = ""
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
        model.onTalk = { [weak self] in self?.talk() }
        model.onCancel = { [weak self] in self?.cancel() }
        model.onUndo = { [weak self] in self?.undo() }
        // iOS knows how the people in their contacts are written.
        requestSupplementaryLexicon { [weak self] lexicon in
            let people = lexicon.entries.map(\.documentText)
            Task { @MainActor in self?.people = people }
        }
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
        if model.startsAtOnce { begin() }
    }

    /// The app in front goes away, and with it the place for the text.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if model.state.isListening { end() }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        look()
    }

    /// Sees what stands before the cursor: whether a sentence begins, and whether the last text can still be taken back.
    private func look() {
        let proxy = textDocumentProxy, before = proxy.documentContextBeforeInput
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
        switch act {
        case .press(.text(let text)):
            proxy.insertText(text)
            // A sign is mostly the only one, and letters follow.
            if text == "'" { model.page = .letters }
        case .press(.space):
            let isFullStop = .now < lastSpace + .milliseconds(700) && Typing.isFullStop(after: proxy.documentContextBeforeInput)
            if isFullStop { proxy.deleteBackward() }
            proxy.insertText(isFullStop ? ". " : " ")
            (lastSpace, model.page) = (.now, .letters)
        case .press(.enter):
            proxy.insertText("\n")
            model.page = .letters
        case .press(.delete): proxy.deleteBackward()
        case .deleteWord: for _ in 0..<Typing.lengthOfTheLastWord(in: proxy.documentContextBeforeInput) { proxy.deleteBackward() }
        case .moveCursor(let steps): return proxy.adjustTextPosition(byCharacterOffset: steps)
        case .press(.page(let page)): return model.page = page
        case .press(.globe): return advanceToNextInputMode()
        case .press(.shift):
            // Twice means capitals until the next tap.
            model.shift = model.shift == .locked ? .off : .now < lastShift + .milliseconds(350) ? .locked : model.shift == .off ? .once : .off
            return lastShift = .now
        }
        look()
    }

    private func undo() {
        guard model.canUndo else { return }
        for _ in last { textDocumentProxy.deleteBackward() }
        last = ""
        look()
    }

    // MARK: - Talking

    private func talk() { model.state.isListening ? end() : begin() }

    private func cancel() {
        isCancelled = true
        end()
    }

    private func begin() {
        guard model.state != .working else { return }
        guard hasFullAccess else { return model.state = .trouble("Switch on “Allow Full Access” for Downstroke in Settings, Keyboards") }
        guard AVAudioApplication.shared.recordPermission == .granted else { return model.state = .trouble("Open Downstroke once and allow the microphone") }
        if let problem = speech.problem { return model.state = .trouble(problem) }
        tap.prepare()
        (isCancelled, model.words) = (false, "")
        model.state = .opening
        speech.begin(names: words.all + people) { [weak self] in self?.model.words = $0 }
        microphone.start()
    }

    private func end() {
        guard model.state.isListening else { return }
        microphone.stop()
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
        let proxy = textDocumentProxy, names = names
        var text = PhoneTidy.tidied(heard, names: names)
        // A message of one sentence has no full stop.
        if proxy.returnKeyType == .send, text.hasSuffix("."), !text.dropLast().contains(where: { ".?!".contains($0) }) { text.removeLast() }
        text = Fit.fitted(text, before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput, last: last) {
            !names.stand(atTheStartOf: text) && Fit.isKnown($0)
        }
        proxy.insertText(text)
        last = text
        look()
    }
}

/// The same clean-up as on the Mac, without the part that needs the language model of macOS.
enum PhoneTidy {
    static func tidied(_ heard: String, names: SoundAlikes) -> String {
        Breaks.split(names.corrected(heard)).map { part in
            SpokenCorrections.pieces(of: Stumbles.removed(from: part.text)).map { piece in
                guard piece.mayBeWrong, let plain = PlainCorrections.carriedOut(piece.text.trimmingCharacters(in: .whitespaces)) else { return piece.text }
                return plain + piece.text.reversed().prefix(while: \.isWhitespace).reversed()
            }.joined() + part.end
        }.joined()
    }
}
