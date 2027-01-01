import AppKit
import Carbon.HIToolbox

/// Why a text was not written. In every case it lies on the clipboard.
public enum DeskError: LocalizedError, Equatable {
    /// The keyboard is no longer where the text was meant for.
    case elsewhere
    /// It took so long that the person has gone on without it.
    case late
    case password
    case noField
    /// With the name of the app.
    case notTaken(by: String)
    case notAllowed(in: String)
    /// It is gone, or nobody can be sure which words are it.
    case lastNotFound
    case notSelected
    case stillSelected

    /// One line for the person.
    public var errorDescription: String? {
        let reason = switch self {
        case .elsewhere: "You went somewhere else."
        case .late: "This took too long."
        case .password: "This is a password field."
        case .noField: "There is no text field here."
        case .notTaken(let app): "\(app.isEmpty ? "The app" : app) did not take it."
        case .notAllowed(let app): "I may not write in \(app.isEmpty ? "this app" : app)."
        case .lastNotFound: "I cannot find the last text."
        case .notSelected: "Your selection is gone."
        case .stillSelected: "Your selection would be lost."
        }
        return reason + " Your text is on the clipboard."
    }
}

/// Finds out where the cursor is, and writes there.
public actor Desk {
    /// Other apps answer when they like. Whoever waits for them has a thread of its own.
    private let queue = DispatchSerialQueue(label: "dictation.desk", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let reader: any Reader, keyboard: @MainActor () -> Keyboard, keys: Keys, clipboard: Clipboard
    /// How many seconds an app has to take a text, and how long the text then stays on the clipboard. Some read it several times, and
    /// a clipboard manager can have been the first.
    private let patience: Double
    private var last: LastText?
    /// The last paste, once the app has all of it.
    private var taken: Clipboard.Loan?

    public init() {
        // Where the person has chosen single apps, macOS lets keys through only on this way.
        self.init(reader: FieldReader(), keyboard: Keyboard.now, post: { $0.post(tap: .cgSessionEventTap) }, board: .general, patience: 1)
    }

    /// Tests have a pretend app, a keyboard that nobody can change, and a clipboard of their own.
    init(reader: any Reader, keyboard: @escaping @MainActor () -> Keyboard, post: @escaping (CGEvent) -> Void, board: NSPasteboard, patience: Double) {
        (self.reader, self.keyboard, self.patience) = (reader, keyboard, patience)
        (keys, clipboard) = (Keys(post: post), Clipboard(board))
    }

    /// Whether texts are pasted. Otherwise they are typed, because macOS would ask before the app can keep what the person has copied.
    /// They can allow it for good in the system settings, once macOS has asked them.
    @MainActor public static var canPaste: Bool { NSPasteboard.general.accessBehavior == .alwaysAllow }

    /// Call it when another app comes to the front: a browser tells about its fields only two seconds after the first question. It reads
    /// nothing, asks only apps that are made of web pages, and each of them once.
    public func wake() async {
        // An app that is only just starting does not answer yet.
        for _ in 0..<5 {
            if reader.wake() { return }
            try? await Task.sleep(for: .seconds(patience))
        }
    }

    /// Call it when the person presses Command. What they had copied is then on the clipboard at once, and not only a second after the
    /// last text, so that they can paste it. A text that the app has not taken yet stays.
    public func giveBack() {
        if let taken { withClipboard { $0.giveBack(taken) } }
        taken = nil
    }

    /// Where the keyboard is now. It takes a few thousandths of a second, and about a tenth when the app hangs.
    ///
    /// `sincePress` is how long the person has not pressed a key or clicked, other than those for talking. Where an app does not say
    /// what stands before the cursor, it is the last text from here, if the person has touched nothing since.
    public func place(sincePress: Duration = .zero) -> Place {
        let spot = reader.look()
        var place = spot.place
        (place.element, place.caret) = (spot.field, spot.caret)
        if let last, isRightBehindIt(spot, sincePress) { place.field = .text(before: last.text, selection: "", after: nil) }
        return place
    }

    /// Writes a text where the keyboard is now, instead of what is selected there, and exactly as it is. `Fit` makes it fit. Only in a
    /// terminal it becomes one line with a space behind it.
    /// It returns once the app has taken the text. What the person had copied is on the clipboard again a second later.
    ///
    /// `place` is where the text was meant for. When the person has gone to another window or another field since, it is not written, and
    /// neither when it comes more than ten seconds later and they have gone on. `sincePress` is the same as in `place`.
    /// With `behindSelection`, what is selected stays and the text comes behind it.
    public func insert(_ text: String, at place: Place? = nil, behindSelection: Bool = false, sincePress: Duration = .zero) async throws {
        guard !text.isEmpty else { return }
        let press = ContinuousClock.now - sincePress, keyboard = await keyboard()
        guard behindSelection else { return try write(text, meantFor: place, press, keyboard) }
        let spot = try target(for: text, meantFor: place, press)
        if let field = spot.field, let selection = spot.caret, !selection.isEmpty {
            let end = selection.upperBound..<selection.upperBound
            // Nearly every field does the same for this key, also one that does not let anybody else select.
            if reader.select(end, in: field) == nil {
                keys.press(CGKeyCode(kVK_RightArrow))
                _ = happens { reader.look().caret == end }
            }
        }
        try write(text, meantFor: place, press, keyboard, when: { $0?.isEmpty != false }, orElse: .stillSelected)
    }

    /// Puts another version in the place of what was selected in `place`, or else of the last text, and leaves everything else as it is.
    /// One undo brings the old version back, other than in a terminal. `sincePress` and `place` are the same as in `place` and `insert`.
    ///
    /// When the person has corrected something in the last text, the corrected one goes. When it is not certain which words are meant,
    /// nothing happens to them and this throws.
    public func replace(with text: String, sincePress: Duration = .zero, at place: Place? = nil) async throws {
        guard !text.isEmpty else { return }
        let press = ContinuousClock.now - sincePress, keyboard = await keyboard(), spot = try target(for: text, meantFor: place, press)
        if let place, !place.selection.allSatisfy(\.isWhitespace) {
            guard isSelected(in: spot, as: place) else { throw leave(text, .notSelected) }
            return try write(text, meantFor: place, press, keyboard, when: { $0 == place.caret }, orElse: .notSelected)
        }
        if let found = find(in: spot), let field = spot.field {
            guard reader.select(found.stretch, in: field) == found.text else { throw leave(text, .lastNotFound) }
            return try write(text, meantFor: place, press, keyboard, when: { $0 == found.stretch })
        }
        guard isRightBehindIt(spot, sincePress), deletesIt(in: spot) else { throw leave(text, .lastNotFound) }
        try write(text, meantFor: place, press, keyboard)
    }

    /// The last text as it stands there now, and how long ago it was written. Nil when it is gone or the keyboard is in another window.
    public func lastText(sincePress: Duration = .zero) -> (text: String, age: Duration)? {
        let spot = reader.look()
        guard let last else { return nil }
        let text = find(in: spot).map { FieldReader.broken($0.text, as: spot.field.flatMap(reader.text) ?? "") }
        return (text ?? (isRightBehindIt(spot, sincePress) ? last.text : nil)).map { ($0, last.time.duration(to: .now)) }
    }

    /// What the field holds now that the last text went into, also when something else has the keyboard. Nil where the app does not say.
    public func textNow() -> String? {
        last.flatMap { $0.spot.place.isTerminal ? nil : $0.spot.field }.flatMap(reader.text)
    }

    /// Selects the words again that were selected in `place`, if the person has clicked since and the same still stand there.
    private func isSelected(in spot: Spot, as place: Place) -> Bool {
        // On a web page the breaks between paragraphs can be missing.
        func isIt(_ text: String) -> Bool { text.filter { !$0.isNewline } == place.selection.filter { !$0.isNewline } }
        if spot.caret == place.caret { return isIt(spot.place.selection) }
        guard let field = spot.field, let old = place.caret, let all = reader.counted(in: field).map({ Array($0.utf16) }),
              old.upperBound <= all.count, isIt(String(decoding: all[old], as: UTF16.self)) else { return false }
        return reader.select(old, in: field).map(isIt) == true
    }

    // MARK: The last text

    /// Whether the app does not say what stands before the cursor, and nothing can have changed since the last text went there.
    private func isRightBehindIt(_ spot: Spot, _ sincePress: Duration) -> Bool {
        guard let last, !spot.place.isElsewhere(than: last.spot.place), spot.field == last.spot.field, sincePress > last.time.duration(to: .now) else { return false }
        return switch spot.place.field {
        case .unknown, .text(before: nil, _, _), .text(before: "", selection: "", _): true
        default: false
        }
    }

    /// Where a field that tells about its text has the last one now. What a terminal shows is not all to be edited.
    private func find(in spot: Spot) -> (text: String, stretch: Range<Int>)? {
        guard let last, !spot.place.isElsewhere(than: last.spot.place), !spot.place.isTerminal, let field = spot.field,
              let all = reader.counted(in: field), let stretch = last.stretch(in: all) else { return nil }
        return (String(decoding: Array(all.utf16)[stretch], as: UTF16.self), stretch)
    }

    /// Deletes the last text from its end, where nobody can select it.
    private func deletesIt(in spot: Spot) -> Bool {
        // One Delete takes a hidden paste away, and the next ones would take what stands before it. Above 800 letters it takes too long.
        guard let last, case .text = spot.place.field, !last.isHidden, last.text.utf16.count <= 800, !last.text.contains(where: \.isNewline) else { return false }
        return keys.delete(last.text.count) { isStillThere(spot) }
    }

    // MARK: Writing

    /// Nothing in here waits for anybody else, so two texts cannot get mixed up. `isReady` is asked last of all, with what is selected
    /// by then.
    private func write(_ text: String, meantFor place: Place?, _ press: ContinuousClock.Instant, _ keyboard: Keyboard,
                       when isReady: (Range<Int>?) -> Bool = { _ in true }, orElse error: DeskError = .lastNotFound) throws {
        var spot = try target(for: text, meantFor: place, press)
        let text = spot.place.isTerminal ? Self.inOneLine(text) : text
        // Where macOS lets no letters through, they are lost without a word. That nobody takes a paste is noticed.
        let mayType = keyboard.isPlain && spot.reach == .everything
        var isTyped = mayType && Self.losesPastes(spot.place) && !text.contains(where: \.isNewline)
        if !isTyped {
            isTyped = !withClipboard { $0.keep() } && mayType
            // What lies on the clipboard can take a moment to read, and the keyboard can be somewhere else by now.
            spot = try target(for: text, meantFor: place, press)
        }
        guard isReady(spot.caret) else { throw leave(text, error) }
        // An app that hangs by now has named its window when the person had finished.
        spot.place.home = spot.place.home ?? place?.home
        let around = around(spot), pieces = isTyped ? [] : pieces(of: text, in: spot.place)
        guard isTyped ? type(text, in: spot, keyboard) : paste(pieces, in: spot, keyboard) else {
            throw leave(text, !isStillThere(spot) ? .elsewhere : spot.reach == .everything ? .notTaken(by: spot.place.app) : .notAllowed(in: spot.place.app))
        }
        last = LastText(text: text, spot: spot, around: around, isHidden: pieces.contains { $0.utf16.count > Self.longestShown })
    }

    /// A line break in a shell runs what stands before it. And a terminal does not say what stands before the cursor, so without the space
    /// the next text would stick to this one.
    private static func inOneLine(_ text: String) -> String {
        let line = text.replacing(#/\s*\R\s*/#, with: " ")
        return line.last?.isWhitespace == true ? line : line + " "
    }

    /// What the field holds on both sides of the cursor. In an empty one only the hint that explains it, and that goes away.
    private func around(_ spot: Spot) -> (before: String, after: String)? {
        if spot.place.field == .text(before: "", selection: "", after: "") { return ("", "") }
        guard let field = spot.field, let caret = spot.caret, let all = reader.counted(in: field).map({ Array($0.utf16) }),
              caret.upperBound <= all.count else { return nil }
        return (String(decoding: all[..<caret.lowerBound], as: UTF16.self), String(decoding: all[caret.upperBound...], as: UTF16.self))
    }

    private func isStillThere(_ spot: Spot) -> Bool {
        let now = reader.look()
        return !isElsewhere(now, than: spot.place, spot.field, isTouched: false) && now.place.field != .password
    }

    /// Two terminals, two tabs or two chats can share a window, so the field decides where the app names it.
    private func isElsewhere(_ now: Spot, than place: Place, _ old: Place.Element?, isTouched: Bool) -> Bool {
        if now.place.isElsewhere(than: place) { return true }
        // A chat can keep its field when another one is opened. Alone a page only gives itself a new address.
        if isTouched, let here = now.place.page, let there = place.page, (here.host(), here.path()) != (there.host(), there.path()) { return true }
        // An app that names the same field anew with every question says nothing by that.
        guard let old, let field = now.field, field != old, reader.look().field == field else { return false }
        // Many web pages build their field anew by themselves, and then the old one is gone.
        return isTouched || reader.exists(old)
    }

    /// `press` is when the person last pressed a key or clicked.
    private func target(for text: String, meantFor place: Place?, _ press: ContinuousClock.Instant) throws -> Spot {
        let spot = reader.look()
        if let place {
            let isTouched = place.time < press
            if isElsewhere(spot, than: place, place.element, isTouched: isTouched) { throw leave(text, .elsewhere) }
            if isTouched, place.time.duration(to: .now) > .seconds(10) { throw leave(text, .late) }
        }
        switch spot.place.field {
        case .password: throw leave(text, .password)
        case .noField: throw leave(text, .noField)
        case .text, .unknown: if spot.reach == .nothing { throw leave(text, .notAllowed(in: spot.place.app)) }
        }
        return spot
    }

    private func leave(_ text: String, _ reason: DeskError) -> DeskError {
        withClipboard { $0.leave(text) }
        return reason
    }

    /// Goes over to the main thread and waits, so that a text and what belongs to it stay together here.
    private func withClipboard<T: Sendable>(_ use: @MainActor (Clipboard) -> T) -> T {
        DispatchQueue.main.sync { MainActor.assumeIsolated { use(clipboard) } }
    }

    /// Programs in a terminal show a longer paste as "[Pasted text #1]" or the like: Gemini from here on, Claude Code from 800 letters and
    /// Codex from 1,000.
    static let longestShown = 500

    /// In a terminal a long text goes in several pastes, so that the person can read and correct it there.
    private func pieces(of text: String, in place: Place) -> [String] {
        guard place.isTerminal, text.utf16.count > Self.longestShown else { return [text] }
        // Somebody else may read the clipboard too, such as a program that keeps its history. Then nobody can tell when the terminal has
        // taken a piece and the next one may come.
        guard !withClipboard({ $0.lend(text) }).isTaken(within: patience / 50) else { return [text] }
        return Self.pieces(of: text)
    }

    /// Cut between two words, which keep the space behind them.
    static func pieces(of text: String) -> [String] {
        text.matches(of: #/\s*\S+\s*/#).map(\.output).reduce(into: [""]) { pieces, word in
            if !pieces.last!.isEmpty, pieces.last!.utf16.count + word.utf16.count > longestShown { pieces.append("") }
            pieces[pieces.count - 1] += word
        }
    }

    private func paste(_ pieces: [String], in spot: Spot, _ keyboard: Keyboard) -> Bool {
        guard let v = keyboard.v else { return false }
        var loan: Clipboard.Loan?, wait = patience
        taken = nil
        defer {
            Task { [loan, wait] in
                try? await Task.sleep(for: .seconds(wait))
                if let loan { withClipboard { $0.giveBack(loan) } }
            }
        }
        for (i, piece) in pieces.enumerated() {
            if i > 0 {
                // Some programs read the clipboard twice. And what the person has copied meanwhile is theirs from now on.
                usleep(UInt32(patience * 15_000))
                guard isStillThere(spot) else { return false }
                _ = withClipboard { $0.keep() }
            }
            let lent = withClipboard { $0.lend(piece) }
            loan = lent
            keys.press(v, holding: .command)
            var isTaken = lent.isTaken(within: patience), waits = 1
            // An app that no longer names its window hangs. It gets to the cmd+V when it wakes up.
            while !isTaken, waits < 10, spot.place.home != nil, reader.look().place.home == nil { (isTaken, waits) = (lent.isTaken(within: patience), waits + 1) }
            // It has only just woken up, and the cmd+V is the next thing that it gets to.
            if !isTaken, waits > 1 { isTaken = lent.isTaken(within: patience) }
            if isTaken { continue }
            // Letters only go where a field is known to be, because elsewhere they could be shortcuts.
            guard case .text = spot.place.field, keyboard.isPlain, reader.look().place.home != nil, isStillThere(spot) else { return false }
            // A cmd+V that the app gets to only later must find nothing, or the text would stand there twice, or behind what the person had
            // copied. In a browser only the page can hang, and nobody can see that.
            withClipboard { $0.withdraw(lent) }
            if lent.isTaken(within: 0) { continue }
            wait = patience * 10
            return type(pieces[i...].joined(), in: spot, keyboard)
        }
        taken = loan
        return true
    }

    private func type(_ text: String, in spot: Spot, _ keyboard: Keyboard) -> Bool {
        let place = spot.place, isAllTyped = keys.type(text, newLine: { newLine(in: place) }, while: { isStillThere(spot) })
        // A field that says nothing, or that it is empty, is believed.
        guard isAllTyped, case .text(let before?, let selection, _) = place.field, !before.isEmpty || !selection.isEmpty else { return isAllTyped }
        return happens(tries: spot.isOnAPage ? 1000 : 50) { reader.look().place.field != place.field }
    }

    /// An app gets to a key when it has time, and a page can take ten seconds.
    private func happens(tries: Int = 50, _ isDone: () -> Bool) -> Bool {
        for _ in 0..<tries {
            if isDone() { return true }
            usleep(UInt32(patience * 10_000))
        }
        return false
    }

    /// In a chat Return sends, and where it does not, Shift changes nothing or little.
    /// shortcut: goes by the best known apps, ask the field itself once apps can tell.
    private func newLine(in place: Place) {
        let documents = [".textedit", ".notes", ".word", ".excel", ".pages", ".numbers", ".keynote", ".powerpoint", ".mail", ".outlook", ".xcode", ".obsidian", "notion.id"]
        // In a table, Shift goes up instead of down.
        let isDocument = documents.contains(where: place.bundle.lowercased().hasSuffix) || place.window.contains(#/- Google (Docs|Sheets|Slides)/#)
        keys.press(CGKeyCode(kVK_Return), holding: isDocument ? nil : .shift)
    }

    /// Chromium browsers read the clipboard after a cmd+V that a program has pressed, and now and then put nothing into the field.
    /// Typed letters arrive.
    private static func losesPastes(_ place: Place) -> Bool {
        guard case .text = place.field else { return false }
        return ["com.google.Chrome", "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.", "com.vivaldi.Vivaldi",
                "com.operasoftware.Opera", "ai.perplexity.comet"].contains(where: place.bundle.hasPrefix)
    }
}
